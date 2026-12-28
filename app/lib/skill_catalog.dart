// Static owner-approved catalog v1; generated from SHA-256
// e393417b656695bc5ab96c0bc5300d5564cfaefefa5252f80b029f55b41a1390.
// Template parent IDs are taxonomy, not an earned skill or unlock grant.
class SkillTemplate {
  const SkillTemplate(
      {required this.id,
      required this.name,
      required this.category,
      this.parentId});
  final String id, name, category;
  final String? parentId;
  String get rootId => '${id.substring(0, id.lastIndexOf('-'))}-01';
  bool get isRoot => parentId == null;
}

const skillCatalogVersion = 1;
const List<SkillTemplate> skillTemplates = [
  SkillTemplate(
      id: "skill-a01-01",
      name: "Силовая подготовка",
      category: "physical-strength",
      parentId: null),
  SkillTemplate(
      id: "skill-a01-02",
      name: "Тяговая сила",
      category: "physical-strength",
      parentId: "skill-a01-01"),
  SkillTemplate(
      id: "skill-a01-03",
      name: "Жимовая сила",
      category: "physical-strength",
      parentId: "skill-a01-01"),
  SkillTemplate(
      id: "skill-a01-04",
      name: "Силовые движения ног",
      category: "physical-strength",
      parentId: "skill-a01-01"),
  SkillTemplate(
      id: "skill-a01-05",
      name: "Силовая стабилизация корпуса",
      category: "physical-strength",
      parentId: "skill-a01-01"),
  SkillTemplate(
      id: "skill-a01-06",
      name: "Вертикальная тяга",
      category: "physical-strength",
      parentId: "skill-a01-02"),
  SkillTemplate(
      id: "skill-a01-07",
      name: "Горизонтальная тяга",
      category: "physical-strength",
      parentId: "skill-a01-02"),
  SkillTemplate(
      id: "skill-a01-08",
      name: "Подтягивания",
      category: "physical-strength",
      parentId: "skill-a01-02"),
  SkillTemplate(
      id: "skill-a01-09",
      name: "Сгибание рук с сопротивлением",
      category: "physical-strength",
      parentId: "skill-a01-02"),
  SkillTemplate(
      id: "skill-a01-10",
      name: "Удержание силового хвата",
      category: "physical-strength",
      parentId: "skill-a01-02"),
  SkillTemplate(
      id: "skill-a01-11",
      name: "Горизонтальный жим",
      category: "physical-strength",
      parentId: "skill-a01-03"),
  SkillTemplate(
      id: "skill-a01-12",
      name: "Вертикальный жим",
      category: "physical-strength",
      parentId: "skill-a01-03"),
  SkillTemplate(
      id: "skill-a01-13",
      name: "Отжимания",
      category: "physical-strength",
      parentId: "skill-a01-03"),
  SkillTemplate(
      id: "skill-a01-14",
      name: "Разгибание рук с сопротивлением",
      category: "physical-strength",
      parentId: "skill-a01-03"),
  SkillTemplate(
      id: "skill-a01-15",
      name: "Жим с односторонней нагрузкой",
      category: "physical-strength",
      parentId: "skill-a01-03"),
  SkillTemplate(
      id: "skill-a01-16",
      name: "Приседания",
      category: "physical-strength",
      parentId: "skill-a01-04"),
  SkillTemplate(
      id: "skill-a01-17",
      name: "Выпады",
      category: "physical-strength",
      parentId: "skill-a01-04"),
  SkillTemplate(
      id: "skill-a01-18",
      name: "Тазобедренный шарнир",
      category: "physical-strength",
      parentId: "skill-a01-04"),
  SkillTemplate(
      id: "skill-a01-19",
      name: "Подъёмы на носки",
      category: "physical-strength",
      parentId: "skill-a01-04"),
  SkillTemplate(
      id: "skill-a01-20",
      name: "Разгибание бедра с сопротивлением",
      category: "physical-strength",
      parentId: "skill-a01-04"),
  SkillTemplate(
      id: "skill-a01-21",
      name: "Стабилизация в планке",
      category: "physical-strength",
      parentId: "skill-a01-05"),
  SkillTemplate(
      id: "skill-a01-22",
      name: "Сопротивление вращению корпуса",
      category: "physical-strength",
      parentId: "skill-a01-05"),
  SkillTemplate(
      id: "skill-a01-23",
      name: "Статическое удержание корпуса",
      category: "physical-strength",
      parentId: "skill-a01-05"),
  SkillTemplate(
      id: "skill-a01-24",
      name: "Перенос внешней нагрузки",
      category: "physical-strength",
      parentId: "skill-a01-05"),
  SkillTemplate(
      id: "skill-a01-25",
      name: "Сопротивление боковому наклону",
      category: "physical-strength",
      parentId: "skill-a01-05"),
  SkillTemplate(
      id: "skill-a02-01",
      name: "Подвижность и восстановление",
      category: "mobility-recovery",
      parentId: null),
  SkillTemplate(
      id: "skill-a02-02",
      name: "Подвижность суставов",
      category: "mobility-recovery",
      parentId: "skill-a02-01"),
  SkillTemplate(
      id: "skill-a02-03",
      name: "Двигательный контроль",
      category: "mobility-recovery",
      parentId: "skill-a02-01"),
  SkillTemplate(
      id: "skill-a02-04",
      name: "Культура восстановления",
      category: "mobility-recovery",
      parentId: "skill-a02-01"),
  SkillTemplate(
      id: "skill-a02-05",
      name: "Мягкие двигательные практики",
      category: "mobility-recovery",
      parentId: "skill-a02-01"),
  SkillTemplate(
      id: "skill-a02-06",
      name: "Мобильность плечевых суставов",
      category: "mobility-recovery",
      parentId: "skill-a02-02"),
  SkillTemplate(
      id: "skill-a02-07",
      name: "Мобильность тазобедренных суставов",
      category: "mobility-recovery",
      parentId: "skill-a02-02"),
  SkillTemplate(
      id: "skill-a02-08",
      name: "Мобильность голеностопных суставов",
      category: "mobility-recovery",
      parentId: "skill-a02-02"),
  SkillTemplate(
      id: "skill-a02-09",
      name: "Подвижность грудного отдела",
      category: "mobility-recovery",
      parentId: "skill-a02-02"),
  SkillTemplate(
      id: "skill-a02-10",
      name: "Мобильность кистей",
      category: "mobility-recovery",
      parentId: "skill-a02-02"),
  SkillTemplate(
      id: "skill-a02-11",
      name: "Управление положением таза",
      category: "mobility-recovery",
      parentId: "skill-a02-03"),
  SkillTemplate(
      id: "skill-a02-12",
      name: "Контроль лопаток",
      category: "mobility-recovery",
      parentId: "skill-a02-03"),
  SkillTemplate(
      id: "skill-a02-13",
      name: "Статическое равновесие",
      category: "mobility-recovery",
      parentId: "skill-a02-03"),
  SkillTemplate(
      id: "skill-a02-14",
      name: "Динамическое равновесие",
      category: "mobility-recovery",
      parentId: "skill-a02-03"),
  SkillTemplate(
      id: "skill-a02-15",
      name: "Контроль амплитуды движения",
      category: "mobility-recovery",
      parentId: "skill-a02-03"),
  SkillTemplate(
      id: "skill-a02-16",
      name: "Ведение дневника нагрузки",
      category: "mobility-recovery",
      parentId: "skill-a02-04"),
  SkillTemplate(
      id: "skill-a02-17",
      name: "Оценка субъективной усталости",
      category: "mobility-recovery",
      parentId: "skill-a02-04"),
  SkillTemplate(
      id: "skill-a02-18",
      name: "Планирование пауз в занятиях",
      category: "mobility-recovery",
      parentId: "skill-a02-04"),
  SkillTemplate(
      id: "skill-a02-19",
      name: "Организация времени отдыха",
      category: "mobility-recovery",
      parentId: "skill-a02-04"),
  SkillTemplate(
      id: "skill-a02-20",
      name: "Самонаблюдение после занятий",
      category: "mobility-recovery",
      parentId: "skill-a02-04"),
  SkillTemplate(
      id: "skill-a02-21",
      name: "Плавность переходов между позами",
      category: "mobility-recovery",
      parentId: "skill-a02-05"),
  SkillTemplate(
      id: "skill-a02-22",
      name: "Координация медленных движений",
      category: "mobility-recovery",
      parentId: "skill-a02-05"),
  SkillTemplate(
      id: "skill-a02-23",
      name: "Дыхательно-двигательная координация",
      category: "mobility-recovery",
      parentId: "skill-a02-05"),
  SkillTemplate(
      id: "skill-a02-24",
      name: "Мягкая ротация туловища",
      category: "mobility-recovery",
      parentId: "skill-a02-05"),
  SkillTemplate(
      id: "skill-a02-25",
      name: "Осознанность положения тела",
      category: "mobility-recovery",
      parentId: "skill-a02-05"),
  SkillTemplate(
      id: "skill-a03-01",
      name: "Подготовка на выносливость",
      category: "endurance",
      parentId: null),
  SkillTemplate(
      id: "skill-a03-02",
      name: "Пешая и беговая выносливость",
      category: "endurance",
      parentId: "skill-a03-01"),
  SkillTemplate(
      id: "skill-a03-03",
      name: "Циклическая выносливость",
      category: "endurance",
      parentId: "skill-a03-01"),
  SkillTemplate(
      id: "skill-a03-04",
      name: "Управление темпом на дистанции",
      category: "endurance",
      parentId: "skill-a03-01"),
  SkillTemplate(
      id: "skill-a03-05",
      name: "Устойчивость длительного усилия",
      category: "endurance",
      parentId: "skill-a03-01"),
  SkillTemplate(
      id: "skill-a03-06",
      name: "Продолжительная ходьба",
      category: "endurance",
      parentId: "skill-a03-02"),
  SkillTemplate(
      id: "skill-a03-07",
      name: "Бег на непрерывной дистанции",
      category: "endurance",
      parentId: "skill-a03-02"),
  SkillTemplate(
      id: "skill-a03-08",
      name: "Выносливость на подъёмах",
      category: "endurance",
      parentId: "skill-a03-02"),
  SkillTemplate(
      id: "skill-a03-09",
      name: "Чередование ходьбы и бега",
      category: "endurance",
      parentId: "skill-a03-02"),
  SkillTemplate(
      id: "skill-a03-10",
      name: "Передвижение по пересечённой местности",
      category: "endurance",
      parentId: "skill-a03-02"),
  SkillTemplate(
      id: "skill-a03-11",
      name: "Длительная езда на велосипеде",
      category: "endurance",
      parentId: "skill-a03-03"),
  SkillTemplate(
      id: "skill-a03-12",
      name: "Дистанционное плавание",
      category: "endurance",
      parentId: "skill-a03-03"),
  SkillTemplate(
      id: "skill-a03-13",
      name: "Продолжительная гребля",
      category: "endurance",
      parentId: "skill-a03-03"),
  SkillTemplate(
      id: "skill-a03-14",
      name: "Выносливость на эллипсоиде",
      category: "endurance",
      parentId: "skill-a03-03"),
  SkillTemplate(
      id: "skill-a03-15",
      name: "Продолжительная работа на лыжах",
      category: "endurance",
      parentId: "skill-a03-03"),
  SkillTemplate(
      id: "skill-a03-16",
      name: "Распределение усилий по дистанции",
      category: "endurance",
      parentId: "skill-a03-04"),
  SkillTemplate(
      id: "skill-a03-17",
      name: "Поддержание равномерного темпа",
      category: "endurance",
      parentId: "skill-a03-04"),
  SkillTemplate(
      id: "skill-a03-18",
      name: "Контроль ускорений",
      category: "endurance",
      parentId: "skill-a03-04"),
  SkillTemplate(
      id: "skill-a03-19",
      name: "Перестройка темпа по рельефу",
      category: "endurance",
      parentId: "skill-a03-04"),
  SkillTemplate(
      id: "skill-a03-20",
      name: "Оценка пройденных отрезков",
      category: "endurance",
      parentId: "skill-a03-04"),
  SkillTemplate(
      id: "skill-a03-21",
      name: "Ритмическая устойчивость движений",
      category: "endurance",
      parentId: "skill-a03-05"),
  SkillTemplate(
      id: "skill-a03-22",
      name: "Сохранение концентрации на дистанции",
      category: "endurance",
      parentId: "skill-a03-05"),
  SkillTemplate(
      id: "skill-a03-23",
      name: "Оценка субъективной интенсивности усилия",
      category: "endurance",
      parentId: "skill-a03-05"),
  SkillTemplate(
      id: "skill-a03-24",
      name: "Переход между видами циклической нагрузки",
      category: "endurance",
      parentId: "skill-a03-05"),
  SkillTemplate(
      id: "skill-a03-25",
      name: "Поддержание техники в длительном упражнении",
      category: "endurance",
      parentId: "skill-a03-05"),
  SkillTemplate(
      id: "skill-a04-01",
      name: "Спортивная техника",
      category: "sports-technique",
      parentId: null),
  SkillTemplate(
      id: "skill-a04-02",
      name: "Техника бега",
      category: "sports-technique",
      parentId: "skill-a04-01"),
  SkillTemplate(
      id: "skill-a04-03",
      name: "Техника плавания",
      category: "sports-technique",
      parentId: "skill-a04-01"),
  SkillTemplate(
      id: "skill-a04-04",
      name: "Координация игровых видов спорта",
      category: "sports-technique",
      parentId: "skill-a04-01"),
  SkillTemplate(
      id: "skill-a04-05",
      name: "Техника езды на велосипеде",
      category: "sports-technique",
      parentId: "skill-a04-01"),
  SkillTemplate(
      id: "skill-a04-06",
      name: "Беговая постановка стопы",
      category: "sports-technique",
      parentId: "skill-a04-02"),
  SkillTemplate(
      id: "skill-a04-07",
      name: "Беговая работа рук",
      category: "sports-technique",
      parentId: "skill-a04-02"),
  SkillTemplate(
      id: "skill-a04-08",
      name: "Согласование беговых шагов",
      category: "sports-technique",
      parentId: "skill-a04-02"),
  SkillTemplate(
      id: "skill-a04-09",
      name: "Смена направления в беге",
      category: "sports-technique",
      parentId: "skill-a04-02"),
  SkillTemplate(
      id: "skill-a04-10",
      name: "Стартовое ускорение",
      category: "sports-technique",
      parentId: "skill-a04-02"),
  SkillTemplate(
      id: "skill-a04-11",
      name: "Кроль",
      category: "sports-technique",
      parentId: "skill-a04-03"),
  SkillTemplate(
      id: "skill-a04-12",
      name: "Брасс",
      category: "sports-technique",
      parentId: "skill-a04-03"),
  SkillTemplate(
      id: "skill-a04-13",
      name: "Плавание на спине",
      category: "sports-technique",
      parentId: "skill-a04-03"),
  SkillTemplate(
      id: "skill-a04-14",
      name: "Повороты у бортика",
      category: "sports-technique",
      parentId: "skill-a04-03"),
  SkillTemplate(
      id: "skill-a04-15",
      name: "Координация гребка и дыхания",
      category: "sports-technique",
      parentId: "skill-a04-03"),
  SkillTemplate(
      id: "skill-a04-16",
      name: "Приём мяча",
      category: "sports-technique",
      parentId: "skill-a04-04"),
  SkillTemplate(
      id: "skill-a04-17",
      name: "Передача мяча",
      category: "sports-technique",
      parentId: "skill-a04-04"),
  SkillTemplate(
      id: "skill-a04-18",
      name: "Ведение мяча",
      category: "sports-technique",
      parentId: "skill-a04-04"),
  SkillTemplate(
      id: "skill-a04-19",
      name: "Бросок в цель",
      category: "sports-technique",
      parentId: "skill-a04-04"),
  SkillTemplate(
      id: "skill-a04-20",
      name: "Перемещение без мяча",
      category: "sports-technique",
      parentId: "skill-a04-04"),
  SkillTemplate(
      id: "skill-a04-21",
      name: "Равновесие на велосипеде",
      category: "sports-technique",
      parentId: "skill-a04-05"),
  SkillTemplate(
      id: "skill-a04-22",
      name: "Переключение передач на велосипеде",
      category: "sports-technique",
      parentId: "skill-a04-05"),
  SkillTemplate(
      id: "skill-a04-23",
      name: "Торможение на велосипеде",
      category: "sports-technique",
      parentId: "skill-a04-05"),
  SkillTemplate(
      id: "skill-a04-24",
      name: "Прохождение поворотов на велосипеде",
      category: "sports-technique",
      parentId: "skill-a04-05"),
  SkillTemplate(
      id: "skill-a04-25",
      name: "Велосипедная каденция",
      category: "sports-technique",
      parentId: "skill-a04-05"),
  SkillTemplate(
      id: "skill-a05-01",
      name: "Учебные стратегии и память",
      category: "learning-memory",
      parentId: null),
  SkillTemplate(
      id: "skill-a05-02",
      name: "Осмысление учебного материала",
      category: "learning-memory",
      parentId: "skill-a05-01"),
  SkillTemplate(
      id: "skill-a05-03",
      name: "Приёмы запоминания",
      category: "learning-memory",
      parentId: "skill-a05-01"),
  SkillTemplate(
      id: "skill-a05-04",
      name: "Организация учебного процесса",
      category: "learning-memory",
      parentId: "skill-a05-01"),
  SkillTemplate(
      id: "skill-a05-05",
      name: "Проверка усвоения знаний",
      category: "learning-memory",
      parentId: "skill-a05-01"),
  SkillTemplate(
      id: "skill-a05-06",
      name: "Выделение главной мысли",
      category: "learning-memory",
      parentId: "skill-a05-02"),
  SkillTemplate(
      id: "skill-a05-07",
      name: "Связывание новых понятий с известными",
      category: "learning-memory",
      parentId: "skill-a05-02"),
  SkillTemplate(
      id: "skill-a05-08",
      name: "Структурирование конспекта",
      category: "learning-memory",
      parentId: "skill-a05-02"),
  SkillTemplate(
      id: "skill-a05-09",
      name: "Самостоятельное объяснение темы",
      category: "learning-memory",
      parentId: "skill-a05-02"),
  SkillTemplate(
      id: "skill-a05-10",
      name: "Сравнение учебных примеров",
      category: "learning-memory",
      parentId: "skill-a05-02"),
  SkillTemplate(
      id: "skill-a05-11",
      name: "Ассоциативное запоминание",
      category: "learning-memory",
      parentId: "skill-a05-03"),
  SkillTemplate(
      id: "skill-a05-12",
      name: "Интервальное повторение",
      category: "learning-memory",
      parentId: "skill-a05-03"),
  SkillTemplate(
      id: "skill-a05-13",
      name: "Запоминание по образам",
      category: "learning-memory",
      parentId: "skill-a05-03"),
  SkillTemplate(
      id: "skill-a05-14",
      name: "Группировка информации",
      category: "learning-memory",
      parentId: "skill-a05-03"),
  SkillTemplate(
      id: "skill-a05-15",
      name: "Воспроизведение по памяти",
      category: "learning-memory",
      parentId: "skill-a05-03"),
  SkillTemplate(
      id: "skill-a05-16",
      name: "Формулирование учебной цели",
      category: "learning-memory",
      parentId: "skill-a05-04"),
  SkillTemplate(
      id: "skill-a05-17",
      name: "Разбиение темы на блоки",
      category: "learning-memory",
      parentId: "skill-a05-04"),
  SkillTemplate(
      id: "skill-a05-18",
      name: "Подготовка учебного плана",
      category: "learning-memory",
      parentId: "skill-a05-04"),
  SkillTemplate(
      id: "skill-a05-19",
      name: "Поиск учебных источников",
      category: "learning-memory",
      parentId: "skill-a05-04"),
  SkillTemplate(
      id: "skill-a05-20",
      name: "Подготовка материалов для занятия",
      category: "learning-memory",
      parentId: "skill-a05-04"),
  SkillTemplate(
      id: "skill-a05-21",
      name: "Самопроверка без подсказок",
      category: "learning-memory",
      parentId: "skill-a05-05"),
  SkillTemplate(
      id: "skill-a05-22",
      name: "Составление проверочных вопросов",
      category: "learning-memory",
      parentId: "skill-a05-05"),
  SkillTemplate(
      id: "skill-a05-23",
      name: "Анализ ошибок обучения",
      category: "learning-memory",
      parentId: "skill-a05-05"),
  SkillTemplate(
      id: "skill-a05-24",
      name: "Перенос знаний на новую задачу",
      category: "learning-memory",
      parentId: "skill-a05-05"),
  SkillTemplate(
      id: "skill-a05-25",
      name: "Оценка уровня понимания темы",
      category: "learning-memory",
      parentId: "skill-a05-05"),
  SkillTemplate(
      id: "skill-a06-01",
      name: "Владение иностранными языками",
      category: "languages",
      parentId: null),
  SkillTemplate(
      id: "skill-a06-02",
      name: "Аудирование на иностранном языке",
      category: "languages",
      parentId: "skill-a06-01"),
  SkillTemplate(
      id: "skill-a06-03",
      name: "Устная иностранная речь",
      category: "languages",
      parentId: "skill-a06-01"),
  SkillTemplate(
      id: "skill-a06-04",
      name: "Чтение иностранного текста",
      category: "languages",
      parentId: "skill-a06-01"),
  SkillTemplate(
      id: "skill-a06-05",
      name: "Письмо на иностранном языке",
      category: "languages",
      parentId: "skill-a06-01"),
  SkillTemplate(
      id: "skill-a06-06",
      name: "Распознавание связной иностранной речи",
      category: "languages",
      parentId: "skill-a06-02"),
  SkillTemplate(
      id: "skill-a06-07",
      name: "Различение непривычных звуков",
      category: "languages",
      parentId: "skill-a06-02"),
  SkillTemplate(
      id: "skill-a06-08",
      name: "Слушание иноязычной речи без субтитров",
      category: "languages",
      parentId: "skill-a06-02"),
  SkillTemplate(
      id: "skill-a06-09",
      name: "Понимание разных акцентов",
      category: "languages",
      parentId: "skill-a06-02"),
  SkillTemplate(
      id: "skill-a06-10",
      name: "Выделение смысла иностранного аудио",
      category: "languages",
      parentId: "skill-a06-02"),
  SkillTemplate(
      id: "skill-a06-11",
      name: "Иноязычное произношение",
      category: "languages",
      parentId: "skill-a06-03"),
  SkillTemplate(
      id: "skill-a06-12",
      name: "Интонация в иностранной речи",
      category: "languages",
      parentId: "skill-a06-03"),
  SkillTemplate(
      id: "skill-a06-13",
      name: "Поддержание беседы на иностранном языке",
      category: "languages",
      parentId: "skill-a06-03"),
  SkillTemplate(
      id: "skill-a06-14",
      name: "Пересказ на иностранном языке",
      category: "languages",
      parentId: "skill-a06-03"),
  SkillTemplate(
      id: "skill-a06-15",
      name: "Формулирование вопросов на иностранном языке",
      category: "languages",
      parentId: "skill-a06-03"),
  SkillTemplate(
      id: "skill-a06-16",
      name: "Догадка о значении иностранного слова по контексту",
      category: "languages",
      parentId: "skill-a06-04"),
  SkillTemplate(
      id: "skill-a06-17",
      name: "Распознавание грамматических конструкций",
      category: "languages",
      parentId: "skill-a06-04"),
  SkillTemplate(
      id: "skill-a06-18",
      name: "Чтение иностранного текста по диагонали",
      category: "languages",
      parentId: "skill-a06-04"),
  SkillTemplate(
      id: "skill-a06-19",
      name: "Понимание идиом",
      category: "languages",
      parentId: "skill-a06-04"),
  SkillTemplate(
      id: "skill-a06-20",
      name: "Анализ связок в иностранном тексте",
      category: "languages",
      parentId: "skill-a06-04"),
  SkillTemplate(
      id: "skill-a06-21",
      name: "Иноязычная орфография",
      category: "languages",
      parentId: "skill-a06-05"),
  SkillTemplate(
      id: "skill-a06-22",
      name: "Письменное применение грамматики",
      category: "languages",
      parentId: "skill-a06-05"),
  SkillTemplate(
      id: "skill-a06-23",
      name: "Составление иностранного письма",
      category: "languages",
      parentId: "skill-a06-05"),
  SkillTemplate(
      id: "skill-a06-24",
      name: "Письменная передача смысла при переводе",
      category: "languages",
      parentId: "skill-a06-05"),
  SkillTemplate(
      id: "skill-a06-25",
      name: "Редактирование иноязычного текста",
      category: "languages",
      parentId: "skill-a06-05"),
  SkillTemplate(
      id: "skill-a07-01",
      name: "Письменная и устная коммуникация",
      category: "writing-speaking",
      parentId: null),
  SkillTemplate(
      id: "skill-a07-02",
      name: "Редактирование текста",
      category: "writing-speaking",
      parentId: "skill-a07-01"),
  SkillTemplate(
      id: "skill-a07-03",
      name: "Создание текстов",
      category: "writing-speaking",
      parentId: "skill-a07-01"),
  SkillTemplate(
      id: "skill-a07-04",
      name: "Публичное выступление",
      category: "writing-speaking",
      parentId: "skill-a07-01"),
  SkillTemplate(
      id: "skill-a07-05",
      name: "Аргументированный разговор",
      category: "writing-speaking",
      parentId: "skill-a07-01"),
  SkillTemplate(
      id: "skill-a07-06",
      name: "Выстраивание абзацев",
      category: "writing-speaking",
      parentId: "skill-a07-02"),
  SkillTemplate(
      id: "skill-a07-07",
      name: "Устранение словесных повторов",
      category: "writing-speaking",
      parentId: "skill-a07-02"),
  SkillTemplate(
      id: "skill-a07-08",
      name: "Смысловая связность текста",
      category: "writing-speaking",
      parentId: "skill-a07-02"),
  SkillTemplate(
      id: "skill-a07-09",
      name: "Проверка пунктуации",
      category: "writing-speaking",
      parentId: "skill-a07-02"),
  SkillTemplate(
      id: "skill-a07-10",
      name: "Упрощение сложных формулировок",
      category: "writing-speaking",
      parentId: "skill-a07-02"),
  SkillTemplate(
      id: "skill-a07-11",
      name: "Разработка плана статьи",
      category: "writing-speaking",
      parentId: "skill-a07-03"),
  SkillTemplate(
      id: "skill-a07-12",
      name: "Описание наблюдений",
      category: "writing-speaking",
      parentId: "skill-a07-03"),
  SkillTemplate(
      id: "skill-a07-13",
      name: "Написание эссе",
      category: "writing-speaking",
      parentId: "skill-a07-03"),
  SkillTemplate(
      id: "skill-a07-14",
      name: "Конструирование диалога в тексте",
      category: "writing-speaking",
      parentId: "skill-a07-03"),
  SkillTemplate(
      id: "skill-a07-15",
      name: "Подготовка краткой аннотации",
      category: "writing-speaking",
      parentId: "skill-a07-03"),
  SkillTemplate(
      id: "skill-a07-16",
      name: "Построение структуры выступления",
      category: "writing-speaking",
      parentId: "skill-a07-04"),
  SkillTemplate(
      id: "skill-a07-17",
      name: "Управление темпом речи",
      category: "writing-speaking",
      parentId: "skill-a07-04"),
  SkillTemplate(
      id: "skill-a07-18",
      name: "Чёткая артикуляция",
      category: "writing-speaking",
      parentId: "skill-a07-04"),
  SkillTemplate(
      id: "skill-a07-19",
      name: "Ответы на вопросы аудитории",
      category: "writing-speaking",
      parentId: "skill-a07-04"),
  SkillTemplate(
      id: "skill-a07-20",
      name: "Выступление без полного текста",
      category: "writing-speaking",
      parentId: "skill-a07-04"),
  SkillTemplate(
      id: "skill-a07-21",
      name: "Формулирование тезиса",
      category: "writing-speaking",
      parentId: "skill-a07-05"),
  SkillTemplate(
      id: "skill-a07-22",
      name: "Подбор аргументов",
      category: "writing-speaking",
      parentId: "skill-a07-05"),
  SkillTemplate(
      id: "skill-a07-23",
      name: "Разбор возражений",
      category: "writing-speaking",
      parentId: "skill-a07-05"),
  SkillTemplate(
      id: "skill-a07-24",
      name: "Различение доводов и примеров",
      category: "writing-speaking",
      parentId: "skill-a07-05"),
  SkillTemplate(
      id: "skill-a07-25",
      name: "Подведение итогов обсуждения",
      category: "writing-speaking",
      parentId: "skill-a07-05"),
  SkillTemplate(
      id: "skill-a08-01",
      name: "Математика и логическое мышление",
      category: "math-logic",
      parentId: null),
  SkillTemplate(
      id: "skill-a08-02",
      name: "Алгебраические преобразования",
      category: "math-logic",
      parentId: "skill-a08-01"),
  SkillTemplate(
      id: "skill-a08-03",
      name: "Геометрическое мышление",
      category: "math-logic",
      parentId: "skill-a08-01"),
  SkillTemplate(
      id: "skill-a08-04",
      name: "Вероятность и статистика",
      category: "math-logic",
      parentId: "skill-a08-01"),
  SkillTemplate(
      id: "skill-a08-05",
      name: "Формальная логика",
      category: "math-logic",
      parentId: "skill-a08-01"),
  SkillTemplate(
      id: "skill-a08-06",
      name: "Решение линейных уравнений",
      category: "math-logic",
      parentId: "skill-a08-02"),
  SkillTemplate(
      id: "skill-a08-07",
      name: "Преобразование многочленов",
      category: "math-logic",
      parentId: "skill-a08-02"),
  SkillTemplate(
      id: "skill-a08-08",
      name: "Решение систем уравнений",
      category: "math-logic",
      parentId: "skill-a08-02"),
  SkillTemplate(
      id: "skill-a08-09",
      name: "Чтение графиков функций",
      category: "math-logic",
      parentId: "skill-a08-02"),
  SkillTemplate(
      id: "skill-a08-10",
      name: "Работа с показателями и логарифмами",
      category: "math-logic",
      parentId: "skill-a08-02"),
  SkillTemplate(
      id: "skill-a08-11",
      name: "Построение геометрических фигур",
      category: "math-logic",
      parentId: "skill-a08-03"),
  SkillTemplate(
      id: "skill-a08-12",
      name: "Доказательство геометрических свойств",
      category: "math-logic",
      parentId: "skill-a08-03"),
  SkillTemplate(
      id: "skill-a08-13",
      name: "Применение подобия",
      category: "math-logic",
      parentId: "skill-a08-03"),
  SkillTemplate(
      id: "skill-a08-14",
      name: "Расчёт площадей и объёмов",
      category: "math-logic",
      parentId: "skill-a08-03"),
  SkillTemplate(
      id: "skill-a08-15",
      name: "Пространственная визуализация",
      category: "math-logic",
      parentId: "skill-a08-03"),
  SkillTemplate(
      id: "skill-a08-16",
      name: "Расчёт вероятностей событий",
      category: "math-logic",
      parentId: "skill-a08-04"),
  SkillTemplate(
      id: "skill-a08-17",
      name: "Комбинаторный подсчёт",
      category: "math-logic",
      parentId: "skill-a08-04"),
  SkillTemplate(
      id: "skill-a08-18",
      name: "Описание распределений данных",
      category: "math-logic",
      parentId: "skill-a08-04"),
  SkillTemplate(
      id: "skill-a08-19",
      name: "Оценка статистического разброса",
      category: "math-logic",
      parentId: "skill-a08-04"),
  SkillTemplate(
      id: "skill-a08-20",
      name: "Проверка статистических гипотез",
      category: "math-logic",
      parentId: "skill-a08-04"),
  SkillTemplate(
      id: "skill-a08-21",
      name: "Работа с логическими связками",
      category: "math-logic",
      parentId: "skill-a08-05"),
  SkillTemplate(
      id: "skill-a08-22",
      name: "Проверка истинности высказываний",
      category: "math-logic",
      parentId: "skill-a08-05"),
  SkillTemplate(
      id: "skill-a08-23",
      name: "Построение дедуктивного вывода",
      category: "math-logic",
      parentId: "skill-a08-05"),
  SkillTemplate(
      id: "skill-a08-24",
      name: "Распознавание логических ошибок",
      category: "math-logic",
      parentId: "skill-a08-05"),
  SkillTemplate(
      id: "skill-a08-25",
      name: "Доказательство от противного",
      category: "math-logic",
      parentId: "skill-a08-05"),
  SkillTemplate(
      id: "skill-a09-01",
      name: "Естественно-научное мышление",
      category: "natural-science",
      parentId: null),
  SkillTemplate(
      id: "skill-a09-02",
      name: "Физическое моделирование",
      category: "natural-science",
      parentId: "skill-a09-01"),
  SkillTemplate(
      id: "skill-a09-03",
      name: "Химическое мышление",
      category: "natural-science",
      parentId: "skill-a09-01"),
  SkillTemplate(
      id: "skill-a09-04",
      name: "Биологические системы",
      category: "natural-science",
      parentId: "skill-a09-01"),
  SkillTemplate(
      id: "skill-a09-05",
      name: "Научно-исследовательские методы",
      category: "natural-science",
      parentId: "skill-a09-01"),
  SkillTemplate(
      id: "skill-a09-06",
      name: "Анализ сил и движения",
      category: "natural-science",
      parentId: "skill-a09-02"),
  SkillTemplate(
      id: "skill-a09-07",
      name: "Описание энергетических преобразований",
      category: "natural-science",
      parentId: "skill-a09-02"),
  SkillTemplate(
      id: "skill-a09-08",
      name: "Чтение электрических схем",
      category: "natural-science",
      parentId: "skill-a09-02"),
  SkillTemplate(
      id: "skill-a09-09",
      name: "Объяснение тепловых явлений",
      category: "natural-science",
      parentId: "skill-a09-02"),
  SkillTemplate(
      id: "skill-a09-10",
      name: "Моделирование световых процессов",
      category: "natural-science",
      parentId: "skill-a09-02"),
  SkillTemplate(
      id: "skill-a09-11",
      name: "Чтение химических формул",
      category: "natural-science",
      parentId: "skill-a09-03"),
  SkillTemplate(
      id: "skill-a09-12",
      name: "Балансировка уравнений реакций",
      category: "natural-science",
      parentId: "skill-a09-03"),
  SkillTemplate(
      id: "skill-a09-13",
      name: "Различение типов химической связи",
      category: "natural-science",
      parentId: "skill-a09-03"),
  SkillTemplate(
      id: "skill-a09-14",
      name: "Расчёт количества вещества",
      category: "natural-science",
      parentId: "skill-a09-03"),
  SkillTemplate(
      id: "skill-a09-15",
      name: "Понимание свойств растворов",
      category: "natural-science",
      parentId: "skill-a09-03"),
  SkillTemplate(
      id: "skill-a09-16",
      name: "Различение уровней организации жизни",
      category: "natural-science",
      parentId: "skill-a09-04"),
  SkillTemplate(
      id: "skill-a09-17",
      name: "Анализ клеточных процессов",
      category: "natural-science",
      parentId: "skill-a09-04"),
  SkillTemplate(
      id: "skill-a09-18",
      name: "Чтение генетических схем",
      category: "natural-science",
      parentId: "skill-a09-04"),
  SkillTemplate(
      id: "skill-a09-19",
      name: "Описание взаимодействий в экосистемах",
      category: "natural-science",
      parentId: "skill-a09-04"),
  SkillTemplate(
      id: "skill-a09-20",
      name: "Сопоставление строения и функции организмов",
      category: "natural-science",
      parentId: "skill-a09-04"),
  SkillTemplate(
      id: "skill-a09-21",
      name: "Формулирование проверяемой гипотезы",
      category: "natural-science",
      parentId: "skill-a09-05"),
  SkillTemplate(
      id: "skill-a09-22",
      name: "Выбор переменных наблюдения",
      category: "natural-science",
      parentId: "skill-a09-05"),
  SkillTemplate(
      id: "skill-a09-23",
      name: "Оценка погрешности измерения",
      category: "natural-science",
      parentId: "skill-a09-05"),
  SkillTemplate(
      id: "skill-a09-24",
      name: "Чтение научных графиков",
      category: "natural-science",
      parentId: "skill-a09-05"),
  SkillTemplate(
      id: "skill-a09-25",
      name: "Различение данных и интерпретации",
      category: "natural-science",
      parentId: "skill-a09-05"),
  SkillTemplate(
      id: "skill-a10-01",
      name: "Программирование",
      category: "programming",
      parentId: null),
  SkillTemplate(
      id: "skill-a10-02",
      name: "Алгоритмы и структуры данных",
      category: "programming",
      parentId: "skill-a10-01"),
  SkillTemplate(
      id: "skill-a10-03",
      name: "Разработка программ",
      category: "programming",
      parentId: "skill-a10-01"),
  SkillTemplate(
      id: "skill-a10-04",
      name: "Тестирование и отладка",
      category: "programming",
      parentId: "skill-a10-01"),
  SkillTemplate(
      id: "skill-a10-05",
      name: "Инженерные практики разработки",
      category: "programming",
      parentId: "skill-a10-01"),
  SkillTemplate(
      id: "skill-a10-06",
      name: "Поиск и сортировка элементов",
      category: "programming",
      parentId: "skill-a10-02"),
  SkillTemplate(
      id: "skill-a10-07",
      name: "Работа со списками и массивами",
      category: "programming",
      parentId: "skill-a10-02"),
  SkillTemplate(
      id: "skill-a10-08",
      name: "Работа со словарями и множествами",
      category: "programming",
      parentId: "skill-a10-02"),
  SkillTemplate(
      id: "skill-a10-09",
      name: "Рекурсивное решение задач",
      category: "programming",
      parentId: "skill-a10-02"),
  SkillTemplate(
      id: "skill-a10-10",
      name: "Оценка сложности алгоритмов",
      category: "programming",
      parentId: "skill-a10-02"),
  SkillTemplate(
      id: "skill-a10-11",
      name: "Декомпозиция функций",
      category: "programming",
      parentId: "skill-a10-03"),
  SkillTemplate(
      id: "skill-a10-12",
      name: "Моделирование объектов в коде",
      category: "programming",
      parentId: "skill-a10-03"),
  SkillTemplate(
      id: "skill-a10-13",
      name: "Чтение и запись файлов программой",
      category: "programming",
      parentId: "skill-a10-03"),
  SkillTemplate(
      id: "skill-a10-14",
      name: "Проектирование интерфейсов модулей",
      category: "programming",
      parentId: "skill-a10-03"),
  SkillTemplate(
      id: "skill-a10-15",
      name: "Обработка исключений",
      category: "programming",
      parentId: "skill-a10-03"),
  SkillTemplate(
      id: "skill-a10-16",
      name: "Написание модульных тестов",
      category: "programming",
      parentId: "skill-a10-04"),
  SkillTemplate(
      id: "skill-a10-17",
      name: "Воспроизведение программной ошибки",
      category: "programming",
      parentId: "skill-a10-04"),
  SkillTemplate(
      id: "skill-a10-18",
      name: "Чтение трассировки стека",
      category: "programming",
      parentId: "skill-a10-04"),
  SkillTemplate(
      id: "skill-a10-19",
      name: "Локализация дефекта в коде",
      category: "programming",
      parentId: "skill-a10-04"),
  SkillTemplate(
      id: "skill-a10-20",
      name: "Проверка граничных случаев",
      category: "programming",
      parentId: "skill-a10-04"),
  SkillTemplate(
      id: "skill-a10-21",
      name: "Работа с системой контроля версий",
      category: "programming",
      parentId: "skill-a10-05"),
  SkillTemplate(
      id: "skill-a10-22",
      name: "Чтение чужого кода",
      category: "programming",
      parentId: "skill-a10-05"),
  SkillTemplate(
      id: "skill-a10-23",
      name: "Рефакторинг без изменения поведения",
      category: "programming",
      parentId: "skill-a10-05"),
  SkillTemplate(
      id: "skill-a10-24",
      name: "Документирование API",
      category: "programming",
      parentId: "skill-a10-05"),
  SkillTemplate(
      id: "skill-a10-25",
      name: "Планирование небольших изменений кода",
      category: "programming",
      parentId: "skill-a10-05"),
  SkillTemplate(
      id: "skill-b01-01",
      name: "Цифровые инструменты",
      category: "digital-tools",
      parentId: null),
  SkillTemplate(
      id: "skill-b01-02",
      name: "Файловая грамотность",
      category: "digital-tools",
      parentId: "skill-b01-01"),
  SkillTemplate(
      id: "skill-b01-03",
      name: "Электронные таблицы",
      category: "digital-tools",
      parentId: "skill-b01-01"),
  SkillTemplate(
      id: "skill-b01-04",
      name: "Цифровая безопасность",
      category: "digital-tools",
      parentId: "skill-b01-01"),
  SkillTemplate(
      id: "skill-b01-05",
      name: "Работа с приложениями",
      category: "digital-tools",
      parentId: "skill-b01-01"),
  SkillTemplate(
      id: "skill-b01-06",
      name: "Структура папок",
      category: "digital-tools",
      parentId: "skill-b01-02"),
  SkillTemplate(
      id: "skill-b01-07",
      name: "Форматы файлов",
      category: "digital-tools",
      parentId: "skill-b01-02"),
  SkillTemplate(
      id: "skill-b01-08",
      name: "Архивирование файлов",
      category: "digital-tools",
      parentId: "skill-b01-02"),
  SkillTemplate(
      id: "skill-b01-09",
      name: "Поиск по документам",
      category: "digital-tools",
      parentId: "skill-b01-02"),
  SkillTemplate(
      id: "skill-b01-10",
      name: "Резервное копирование данных",
      category: "digital-tools",
      parentId: "skill-b01-02"),
  SkillTemplate(
      id: "skill-b01-11",
      name: "Табличные фильтры",
      category: "digital-tools",
      parentId: "skill-b01-03"),
  SkillTemplate(
      id: "skill-b01-12",
      name: "Сортировка табличных данных",
      category: "digital-tools",
      parentId: "skill-b01-03"),
  SkillTemplate(
      id: "skill-b01-13",
      name: "Формулы электронных таблиц",
      category: "digital-tools",
      parentId: "skill-b01-03"),
  SkillTemplate(
      id: "skill-b01-14",
      name: "Проверка табличного ввода",
      category: "digital-tools",
      parentId: "skill-b01-03"),
  SkillTemplate(
      id: "skill-b01-15",
      name: "Диаграммы данных",
      category: "digital-tools",
      parentId: "skill-b01-03"),
  SkillTemplate(
      id: "skill-b01-16",
      name: "Менеджеры паролей",
      category: "digital-tools",
      parentId: "skill-b01-04"),
  SkillTemplate(
      id: "skill-b01-17",
      name: "Двухфакторная аутентификация",
      category: "digital-tools",
      parentId: "skill-b01-04"),
  SkillTemplate(
      id: "skill-b01-18",
      name: "Распознавание фишинга",
      category: "digital-tools",
      parentId: "skill-b01-04"),
  SkillTemplate(
      id: "skill-b01-19",
      name: "Настройки приватности приложений",
      category: "digital-tools",
      parentId: "skill-b01-04"),
  SkillTemplate(
      id: "skill-b01-20",
      name: "Проверка разрешений приложений",
      category: "digital-tools",
      parentId: "skill-b01-04"),
  SkillTemplate(
      id: "skill-b01-21",
      name: "Горячие клавиши",
      category: "digital-tools",
      parentId: "skill-b01-05"),
  SkillTemplate(
      id: "skill-b01-22",
      name: "Организация рабочих пространств",
      category: "digital-tools",
      parentId: "skill-b01-05"),
  SkillTemplate(
      id: "skill-b01-23",
      name: "Экспорт документов",
      category: "digital-tools",
      parentId: "skill-b01-05"),
  SkillTemplate(
      id: "skill-b01-24",
      name: "Синхронизация файлов",
      category: "digital-tools",
      parentId: "skill-b01-05"),
  SkillTemplate(
      id: "skill-b01-25",
      name: "Параметры цифровой доступности",
      category: "digital-tools",
      parentId: "skill-b01-05"),
  SkillTemplate(
      id: "skill-b02-01",
      name: "Дизайн интерфейсов",
      category: "interface-design",
      parentId: null),
  SkillTemplate(
      id: "skill-b02-02",
      name: "Композиция интерфейса",
      category: "interface-design",
      parentId: "skill-b02-01"),
  SkillTemplate(
      id: "skill-b02-03",
      name: "Навигация пользователя",
      category: "interface-design",
      parentId: "skill-b02-01"),
  SkillTemplate(
      id: "skill-b02-04",
      name: "Интерактивное прототипирование",
      category: "interface-design",
      parentId: "skill-b02-01"),
  SkillTemplate(
      id: "skill-b02-05",
      name: "Доступность интерфейса",
      category: "interface-design",
      parentId: "skill-b02-01"),
  SkillTemplate(
      id: "skill-b02-06",
      name: "Модульная сетка интерфейса",
      category: "interface-design",
      parentId: "skill-b02-02"),
  SkillTemplate(
      id: "skill-b02-07",
      name: "Ритм отступов",
      category: "interface-design",
      parentId: "skill-b02-02"),
  SkillTemplate(
      id: "skill-b02-08",
      name: "Визуальная иерархия",
      category: "interface-design",
      parentId: "skill-b02-02"),
  SkillTemplate(
      id: "skill-b02-09",
      name: "Интерфейсная типографика",
      category: "interface-design",
      parentId: "skill-b02-02"),
  SkillTemplate(
      id: "skill-b02-10",
      name: "Цветовые токены интерфейса",
      category: "interface-design",
      parentId: "skill-b02-02"),
  SkillTemplate(
      id: "skill-b02-11",
      name: "Карта экранов",
      category: "interface-design",
      parentId: "skill-b02-03"),
  SkillTemplate(
      id: "skill-b02-12",
      name: "Группировка функций",
      category: "interface-design",
      parentId: "skill-b02-03"),
  SkillTemplate(
      id: "skill-b02-13",
      name: "Понятные названия кнопок",
      category: "interface-design",
      parentId: "skill-b02-03"),
  SkillTemplate(
      id: "skill-b02-14",
      name: "Пустые состояния интерфейса",
      category: "interface-design",
      parentId: "skill-b02-03"),
  SkillTemplate(
      id: "skill-b02-15",
      name: "Сообщения об ошибках в интерфейсе",
      category: "interface-design",
      parentId: "skill-b02-03"),
  SkillTemplate(
      id: "skill-b02-16",
      name: "Эскиз экранной структуры",
      category: "interface-design",
      parentId: "skill-b02-04"),
  SkillTemplate(
      id: "skill-b02-17",
      name: "Повторно используемые компоненты",
      category: "interface-design",
      parentId: "skill-b02-04"),
  SkillTemplate(
      id: "skill-b02-18",
      name: "Состояния интерактивных элементов",
      category: "interface-design",
      parentId: "skill-b02-04"),
  SkillTemplate(
      id: "skill-b02-19",
      name: "Прототип переходов между экранами",
      category: "interface-design",
      parentId: "skill-b02-04"),
  SkillTemplate(
      id: "skill-b02-20",
      name: "Проверка сценария использования",
      category: "interface-design",
      parentId: "skill-b02-04"),
  SkillTemplate(
      id: "skill-b02-21",
      name: "Контраст текста и фона",
      category: "interface-design",
      parentId: "skill-b02-05"),
  SkillTemplate(
      id: "skill-b02-22",
      name: "Размер области нажатия",
      category: "interface-design",
      parentId: "skill-b02-05"),
  SkillTemplate(
      id: "skill-b02-23",
      name: "Клавиатурный фокус",
      category: "interface-design",
      parentId: "skill-b02-05"),
  SkillTemplate(
      id: "skill-b02-24",
      name: "Семантические подписи действий",
      category: "interface-design",
      parentId: "skill-b02-05"),
  SkillTemplate(
      id: "skill-b02-25",
      name: "Масштабирование интерфейсного текста",
      category: "interface-design",
      parentId: "skill-b02-05"),
  SkillTemplate(
      id: "skill-b03-01",
      name: "Рисунок и пиксель-арт",
      category: "drawing-pixel-art",
      parentId: null),
  SkillTemplate(
      id: "skill-b03-02",
      name: "Основы рисунка",
      category: "drawing-pixel-art",
      parentId: "skill-b03-01"),
  SkillTemplate(
      id: "skill-b03-03",
      name: "Цвет и освещение рисунка",
      category: "drawing-pixel-art",
      parentId: "skill-b03-01"),
  SkillTemplate(
      id: "skill-b03-04",
      name: "Пиксельный персонаж",
      category: "drawing-pixel-art",
      parentId: "skill-b03-01"),
  SkillTemplate(
      id: "skill-b03-05",
      name: "Пиксельное окружение",
      category: "drawing-pixel-art",
      parentId: "skill-b03-01"),
  SkillTemplate(
      id: "skill-b03-06",
      name: "Контур предмета",
      category: "drawing-pixel-art",
      parentId: "skill-b03-02"),
  SkillTemplate(
      id: "skill-b03-07",
      name: "Пропорции в рисунке",
      category: "drawing-pixel-art",
      parentId: "skill-b03-02"),
  SkillTemplate(
      id: "skill-b03-08",
      name: "Перспективный набросок",
      category: "drawing-pixel-art",
      parentId: "skill-b03-02"),
  SkillTemplate(
      id: "skill-b03-09",
      name: "Изображение формы и объёма",
      category: "drawing-pixel-art",
      parentId: "skill-b03-02"),
  SkillTemplate(
      id: "skill-b03-10",
      name: "Жестовый набросок",
      category: "drawing-pixel-art",
      parentId: "skill-b03-02"),
  SkillTemplate(
      id: "skill-b03-11",
      name: "Ограниченная художественная палитра",
      category: "drawing-pixel-art",
      parentId: "skill-b03-03"),
  SkillTemplate(
      id: "skill-b03-12",
      name: "Светотень рисунка",
      category: "drawing-pixel-art",
      parentId: "skill-b03-03"),
  SkillTemplate(
      id: "skill-b03-13",
      name: "Цветовой контраст в живописи",
      category: "drawing-pixel-art",
      parentId: "skill-b03-03"),
  SkillTemplate(
      id: "skill-b03-14",
      name: "Изображение цветовых рефлексов",
      category: "drawing-pixel-art",
      parentId: "skill-b03-03"),
  SkillTemplate(
      id: "skill-b03-15",
      name: "Смешение художественных оттенков",
      category: "drawing-pixel-art",
      parentId: "skill-b03-03"),
  SkillTemplate(
      id: "skill-b03-16",
      name: "Читаемый силуэт спрайта",
      category: "drawing-pixel-art",
      parentId: "skill-b03-04"),
  SkillTemplate(
      id: "skill-b03-17",
      name: "Пиксельные кластеры",
      category: "drawing-pixel-art",
      parentId: "skill-b03-04"),
  SkillTemplate(
      id: "skill-b03-18",
      name: "Лицо в малом разрешении",
      category: "drawing-pixel-art",
      parentId: "skill-b03-04"),
  SkillTemplate(
      id: "skill-b03-19",
      name: "Цикл ходьбы спрайта",
      category: "drawing-pixel-art",
      parentId: "skill-b03-04"),
  SkillTemplate(
      id: "skill-b03-20",
      name: "Экспорт спрайт-листа",
      category: "drawing-pixel-art",
      parentId: "skill-b03-04"),
  SkillTemplate(
      id: "skill-b03-21",
      name: "Создание тайлсета",
      category: "drawing-pixel-art",
      parentId: "skill-b03-05"),
  SkillTemplate(
      id: "skill-b03-22",
      name: "Бесшовные пиксельные текстуры",
      category: "drawing-pixel-art",
      parentId: "skill-b03-05"),
  SkillTemplate(
      id: "skill-b03-23",
      name: "Пиксельные предметы окружения",
      category: "drawing-pixel-art",
      parentId: "skill-b03-05"),
  SkillTemplate(
      id: "skill-b03-24",
      name: "Многослойный пиксельный фон",
      category: "drawing-pixel-art",
      parentId: "skill-b03-05"),
  SkillTemplate(
      id: "skill-b03-25",
      name: "Читаемость пиксельной карты",
      category: "drawing-pixel-art",
      parentId: "skill-b03-05"),
  SkillTemplate(
      id: "skill-b04-01",
      name: "Музыка и звук",
      category: "music-sound",
      parentId: null),
  SkillTemplate(
      id: "skill-b04-02",
      name: "Музыкальная грамота",
      category: "music-sound",
      parentId: "skill-b04-01"),
  SkillTemplate(
      id: "skill-b04-03",
      name: "Инструментальная практика",
      category: "music-sound",
      parentId: "skill-b04-01"),
  SkillTemplate(
      id: "skill-b04-04",
      name: "Запись звука",
      category: "music-sound",
      parentId: "skill-b04-01"),
  SkillTemplate(
      id: "skill-b04-05",
      name: "Обработка звука",
      category: "music-sound",
      parentId: "skill-b04-01"),
  SkillTemplate(
      id: "skill-b04-06",
      name: "Чтение нотной записи",
      category: "music-sound",
      parentId: "skill-b04-02"),
  SkillTemplate(
      id: "skill-b04-07",
      name: "Ритмические длительности",
      category: "music-sound",
      parentId: "skill-b04-02"),
  SkillTemplate(
      id: "skill-b04-08",
      name: "Распознавание музыкальных интервалов",
      category: "music-sound",
      parentId: "skill-b04-02"),
  SkillTemplate(
      id: "skill-b04-09",
      name: "Музыкальные лады и гаммы",
      category: "music-sound",
      parentId: "skill-b04-02"),
  SkillTemplate(
      id: "skill-b04-10",
      name: "Строение музыкальных аккордов",
      category: "music-sound",
      parentId: "skill-b04-02"),
  SkillTemplate(
      id: "skill-b04-11",
      name: "Чистая атака ноты",
      category: "music-sound",
      parentId: "skill-b04-03"),
  SkillTemplate(
      id: "skill-b04-12",
      name: "Ровность музыкального темпа",
      category: "music-sound",
      parentId: "skill-b04-03"),
  SkillTemplate(
      id: "skill-b04-13",
      name: "Динамика исполнения",
      category: "music-sound",
      parentId: "skill-b04-03"),
  SkillTemplate(
      id: "skill-b04-14",
      name: "Координация пальцев при игре",
      category: "music-sound",
      parentId: "skill-b04-03"),
  SkillTemplate(
      id: "skill-b04-15",
      name: "Музыкальная фразировка",
      category: "music-sound",
      parentId: "skill-b04-03"),
  SkillTemplate(
      id: "skill-b04-16",
      name: "Расположение микрофона",
      category: "music-sound",
      parentId: "skill-b04-04"),
  SkillTemplate(
      id: "skill-b04-17",
      name: "Уровни аудиозаписи",
      category: "music-sound",
      parentId: "skill-b04-04"),
  SkillTemplate(
      id: "skill-b04-18",
      name: "Оценка фонового шума",
      category: "music-sound",
      parentId: "skill-b04-04"),
  SkillTemplate(
      id: "skill-b04-19",
      name: "Настройка аудиовхода",
      category: "music-sound",
      parentId: "skill-b04-04"),
  SkillTemplate(
      id: "skill-b04-20",
      name: "Организация звуковых дублей",
      category: "music-sound",
      parentId: "skill-b04-04"),
  SkillTemplate(
      id: "skill-b04-21",
      name: "Монтаж звуковых фрагментов",
      category: "music-sound",
      parentId: "skill-b04-05"),
  SkillTemplate(
      id: "skill-b04-22",
      name: "Плавные аудиопереходы",
      category: "music-sound",
      parentId: "skill-b04-05"),
  SkillTemplate(
      id: "skill-b04-23",
      name: "Эквализация звука",
      category: "music-sound",
      parentId: "skill-b04-05"),
  SkillTemplate(
      id: "skill-b04-24",
      name: "Динамическая обработка аудио",
      category: "music-sound",
      parentId: "skill-b04-05"),
  SkillTemplate(
      id: "skill-b04-25",
      name: "Нормализация громкости",
      category: "music-sound",
      parentId: "skill-b04-05"),
  SkillTemplate(
      id: "skill-b05-01",
      name: "Рукоделие и творчество",
      category: "crafts",
      parentId: null),
  SkillTemplate(
      id: "skill-b05-02",
      name: "Бумажные техники",
      category: "crafts",
      parentId: "skill-b05-01"),
  SkillTemplate(
      id: "skill-b05-03",
      name: "Работа с текстилем",
      category: "crafts",
      parentId: "skill-b05-01"),
  SkillTemplate(
      id: "skill-b05-04",
      name: "Декоративная лепка",
      category: "crafts",
      parentId: "skill-b05-01"),
  SkillTemplate(
      id: "skill-b05-05",
      name: "Рукодельное оформление",
      category: "crafts",
      parentId: "skill-b05-01"),
  SkillTemplate(
      id: "skill-b05-06",
      name: "Базовые сгибы оригами",
      category: "crafts",
      parentId: "skill-b05-02"),
  SkillTemplate(
      id: "skill-b05-07",
      name: "Бумажная аппликация",
      category: "crafts",
      parentId: "skill-b05-02"),
  SkillTemplate(
      id: "skill-b05-08",
      name: "Конструкция бумажной открытки",
      category: "crafts",
      parentId: "skill-b05-02"),
  SkillTemplate(
      id: "skill-b05-09",
      name: "Бумажный коллаж",
      category: "crafts",
      parentId: "skill-b05-02"),
  SkillTemplate(
      id: "skill-b05-10",
      name: "Сборка простого блокнота",
      category: "crafts",
      parentId: "skill-b05-02"),
  SkillTemplate(
      id: "skill-b05-11",
      name: "Ручные швейные стежки",
      category: "crafts",
      parentId: "skill-b05-03"),
  SkillTemplate(
      id: "skill-b05-12",
      name: "Пришивание пуговиц",
      category: "crafts",
      parentId: "skill-b05-03"),
  SkillTemplate(
      id: "skill-b05-13",
      name: "Подгибка ткани",
      category: "crafts",
      parentId: "skill-b05-03"),
  SkillTemplate(
      id: "skill-b05-14",
      name: "Чтение простой выкройки",
      category: "crafts",
      parentId: "skill-b05-03"),
  SkillTemplate(
      id: "skill-b05-15",
      name: "Ремонт текстильных изделий",
      category: "crafts",
      parentId: "skill-b05-03"),
  SkillTemplate(
      id: "skill-b05-16",
      name: "Формование пластичного материала",
      category: "crafts",
      parentId: "skill-b05-04"),
  SkillTemplate(
      id: "skill-b05-17",
      name: "Выравнивание поверхности лепки",
      category: "crafts",
      parentId: "skill-b05-04"),
  SkillTemplate(
      id: "skill-b05-18",
      name: "Создание фактуры в лепке",
      category: "crafts",
      parentId: "skill-b05-04"),
  SkillTemplate(
      id: "skill-b05-19",
      name: "Сборка лепных деталей",
      category: "crafts",
      parentId: "skill-b05-04"),
  SkillTemplate(
      id: "skill-b05-20",
      name: "Окрашивание застывших форм",
      category: "crafts",
      parentId: "skill-b05-04"),
  SkillTemplate(
      id: "skill-b05-21",
      name: "Подбор цвета декоративных материалов",
      category: "crafts",
      parentId: "skill-b05-05"),
  SkillTemplate(
      id: "skill-b05-22",
      name: "Композиция декоративного объекта",
      category: "crafts",
      parentId: "skill-b05-05"),
  SkillTemplate(
      id: "skill-b05-23",
      name: "Оформление подарочной упаковки",
      category: "crafts",
      parentId: "skill-b05-05"),
  SkillTemplate(
      id: "skill-b05-24",
      name: "Изготовление трафарета",
      category: "crafts",
      parentId: "skill-b05-05"),
  SkillTemplate(
      id: "skill-b05-25",
      name: "Документирование рукодельного проекта",
      category: "crafts",
      parentId: "skill-b05-05"),
  SkillTemplate(
      id: "skill-b06-01",
      name: "Кулинария",
      category: "cooking",
      parentId: null),
  SkillTemplate(
      id: "skill-b06-02",
      name: "Подготовка продуктов",
      category: "cooking",
      parentId: "skill-b06-01"),
  SkillTemplate(
      id: "skill-b06-03",
      name: "Тепловая обработка",
      category: "cooking",
      parentId: "skill-b06-01"),
  SkillTemplate(
      id: "skill-b06-04",
      name: "Сборка блюд",
      category: "cooking",
      parentId: "skill-b06-01"),
  SkillTemplate(
      id: "skill-b06-05",
      name: "Кухонная безопасность",
      category: "cooking",
      parentId: "skill-b06-01"),
  SkillTemplate(
      id: "skill-b06-06",
      name: "Организация рабочей поверхности кухни",
      category: "cooking",
      parentId: "skill-b06-02"),
  SkillTemplate(
      id: "skill-b06-07",
      name: "Подготовка овощей",
      category: "cooking",
      parentId: "skill-b06-02"),
  SkillTemplate(
      id: "skill-b06-08",
      name: "Кулинарные способы нарезки",
      category: "cooking",
      parentId: "skill-b06-02"),
  SkillTemplate(
      id: "skill-b06-09",
      name: "Отмеривание ингредиентов",
      category: "cooking",
      parentId: "skill-b06-02"),
  SkillTemplate(
      id: "skill-b06-10",
      name: "Подготовка ингредиентов по этапам",
      category: "cooking",
      parentId: "skill-b06-02"),
  SkillTemplate(
      id: "skill-b06-11",
      name: "Приготовление на пару",
      category: "cooking",
      parentId: "skill-b06-03"),
  SkillTemplate(
      id: "skill-b06-12",
      name: "Варка продуктов",
      category: "cooking",
      parentId: "skill-b06-03"),
  SkillTemplate(
      id: "skill-b06-13",
      name: "Запекание в духовке",
      category: "cooking",
      parentId: "skill-b06-03"),
  SkillTemplate(
      id: "skill-b06-14",
      name: "Тушение блюд",
      category: "cooking",
      parentId: "skill-b06-03"),
  SkillTemplate(
      id: "skill-b06-15",
      name: "Приготовление на сковороде",
      category: "cooking",
      parentId: "skill-b06-03"),
  SkillTemplate(
      id: "skill-b06-16",
      name: "Сочетание вкусов",
      category: "cooking",
      parentId: "skill-b06-04"),
  SkillTemplate(
      id: "skill-b06-17",
      name: "Подбор кулинарных специй",
      category: "cooking",
      parentId: "skill-b06-04"),
  SkillTemplate(
      id: "skill-b06-18",
      name: "Сборка простого салата",
      category: "cooking",
      parentId: "skill-b06-04"),
  SkillTemplate(
      id: "skill-b06-19",
      name: "Приготовление базовых соусов",
      category: "cooking",
      parentId: "skill-b06-04"),
  SkillTemplate(
      id: "skill-b06-20",
      name: "Подача готовых блюд",
      category: "cooking",
      parentId: "skill-b06-04"),
  SkillTemplate(
      id: "skill-b06-21",
      name: "Проверка сроков хранения продуктов",
      category: "cooking",
      parentId: "skill-b06-05"),
  SkillTemplate(
      id: "skill-b06-22",
      name: "Разделение сырых и готовых продуктов",
      category: "cooking",
      parentId: "skill-b06-05"),
  SkillTemplate(
      id: "skill-b06-23",
      name: "Безопасное хранение приготовленной еды",
      category: "cooking",
      parentId: "skill-b06-05"),
  SkillTemplate(
      id: "skill-b06-24",
      name: "Гигиена кухонной посуды",
      category: "cooking",
      parentId: "skill-b06-05"),
  SkillTemplate(
      id: "skill-b06-25",
      name: "Чтение состава продуктов",
      category: "cooking",
      parentId: "skill-b06-05"),
  SkillTemplate(
      id: "skill-b07-01",
      name: "Организация дома",
      category: "home-organization",
      parentId: null),
  SkillTemplate(
      id: "skill-b07-02",
      name: "Домашнее хранение",
      category: "home-organization",
      parentId: "skill-b07-01"),
  SkillTemplate(
      id: "skill-b07-03",
      name: "Уборка помещения",
      category: "home-organization",
      parentId: "skill-b07-01"),
  SkillTemplate(
      id: "skill-b07-04",
      name: "Уход за одеждой",
      category: "home-organization",
      parentId: "skill-b07-01"),
  SkillTemplate(
      id: "skill-b07-05",
      name: "Бытовые процессы",
      category: "home-organization",
      parentId: "skill-b07-01"),
  SkillTemplate(
      id: "skill-b07-06",
      name: "Сортировка бытовых вещей",
      category: "home-organization",
      parentId: "skill-b07-02"),
  SkillTemplate(
      id: "skill-b07-07",
      name: "Зонирование мест хранения",
      category: "home-organization",
      parentId: "skill-b07-02"),
  SkillTemplate(
      id: "skill-b07-08",
      name: "Маркировка контейнеров",
      category: "home-organization",
      parentId: "skill-b07-02"),
  SkillTemplate(
      id: "skill-b07-09",
      name: "Хранение сезонных вещей",
      category: "home-organization",
      parentId: "skill-b07-02"),
  SkillTemplate(
      id: "skill-b07-10",
      name: "Организация домашнего запаса",
      category: "home-organization",
      parentId: "skill-b07-02"),
  SkillTemplate(
      id: "skill-b07-11",
      name: "Планирование зон уборки",
      category: "home-organization",
      parentId: "skill-b07-03"),
  SkillTemplate(
      id: "skill-b07-12",
      name: "Уход за мебельными поверхностями",
      category: "home-organization",
      parentId: "skill-b07-03"),
  SkillTemplate(
      id: "skill-b07-13",
      name: "Удаление бытовой пыли",
      category: "home-organization",
      parentId: "skill-b07-03"),
  SkillTemplate(
      id: "skill-b07-14",
      name: "Уход за полами",
      category: "home-organization",
      parentId: "skill-b07-03"),
  SkillTemplate(
      id: "skill-b07-15",
      name: "Организация уборочных принадлежностей",
      category: "home-organization",
      parentId: "skill-b07-03"),
  SkillTemplate(
      id: "skill-b07-16",
      name: "Чтение символов ухода за тканью",
      category: "home-organization",
      parentId: "skill-b07-04"),
  SkillTemplate(
      id: "skill-b07-17",
      name: "Сортировка одежды перед стиркой",
      category: "home-organization",
      parentId: "skill-b07-04"),
  SkillTemplate(
      id: "skill-b07-18",
      name: "Сушка одежды",
      category: "home-organization",
      parentId: "skill-b07-04"),
  SkillTemplate(
      id: "skill-b07-19",
      name: "Складывание чистого белья",
      category: "home-organization",
      parentId: "skill-b07-04"),
  SkillTemplate(
      id: "skill-b07-20",
      name: "Порядок в гардеробе",
      category: "home-organization",
      parentId: "skill-b07-04"),
  SkillTemplate(
      id: "skill-b07-21",
      name: "Проверка запасов расходников",
      category: "home-organization",
      parentId: "skill-b07-05"),
  SkillTemplate(
      id: "skill-b07-22",
      name: "Сортировка домашних отходов",
      category: "home-organization",
      parentId: "skill-b07-05"),
  SkillTemplate(
      id: "skill-b07-23",
      name: "Уход за комнатными растениями",
      category: "home-organization",
      parentId: "skill-b07-05"),
  SkillTemplate(
      id: "skill-b07-24",
      name: "Организация домашних документов",
      category: "home-organization",
      parentId: "skill-b07-05"),
  SkillTemplate(
      id: "skill-b07-25",
      name: "Планирование бытовых поручений",
      category: "home-organization",
      parentId: "skill-b07-05"),
  SkillTemplate(
      id: "skill-b08-01",
      name: "Время и планирование",
      category: "time-planning",
      parentId: null),
  SkillTemplate(
      id: "skill-b08-02",
      name: "Планирование дня",
      category: "time-planning",
      parentId: "skill-b08-01"),
  SkillTemplate(
      id: "skill-b08-03",
      name: "Долгосрочное планирование",
      category: "time-planning",
      parentId: "skill-b08-01"),
  SkillTemplate(
      id: "skill-b08-04",
      name: "Управление вниманием",
      category: "time-planning",
      parentId: "skill-b08-01"),
  SkillTemplate(
      id: "skill-b08-05",
      name: "Обзор задач",
      category: "time-planning",
      parentId: "skill-b08-01"),
  SkillTemplate(
      id: "skill-b08-06",
      name: "Выделение главной задачи дня",
      category: "time-planning",
      parentId: "skill-b08-02"),
  SkillTemplate(
      id: "skill-b08-07",
      name: "Распределение задач по времени",
      category: "time-planning",
      parentId: "skill-b08-02"),
  SkillTemplate(
      id: "skill-b08-08",
      name: "Оценка длительности задачи",
      category: "time-planning",
      parentId: "skill-b08-02"),
  SkillTemplate(
      id: "skill-b08-09",
      name: "Резерв времени между делами",
      category: "time-planning",
      parentId: "skill-b08-02"),
  SkillTemplate(
      id: "skill-b08-10",
      name: "Упорядочивание ежедневного списка",
      category: "time-planning",
      parentId: "skill-b08-02"),
  SkillTemplate(
      id: "skill-b08-11",
      name: "Формулирование долгосрочной цели",
      category: "time-planning",
      parentId: "skill-b08-03"),
  SkillTemplate(
      id: "skill-b08-12",
      name: "Разбиение цели на этапы",
      category: "time-planning",
      parentId: "skill-b08-03"),
  SkillTemplate(
      id: "skill-b08-13",
      name: "Выявление зависимостей задач",
      category: "time-planning",
      parentId: "skill-b08-03"),
  SkillTemplate(
      id: "skill-b08-14",
      name: "Планирование контрольных точек",
      category: "time-planning",
      parentId: "skill-b08-03"),
  SkillTemplate(
      id: "skill-b08-15",
      name: "Корректировка долгосрочного плана",
      category: "time-planning",
      parentId: "skill-b08-03"),
  SkillTemplate(
      id: "skill-b08-16",
      name: "Подготовка места для сосредоточения",
      category: "time-planning",
      parentId: "skill-b08-04"),
  SkillTemplate(
      id: "skill-b08-17",
      name: "Распознавание отвлекающих факторов",
      category: "time-planning",
      parentId: "skill-b08-04"),
  SkillTemplate(
      id: "skill-b08-18",
      name: "Работа над одной задачей",
      category: "time-planning",
      parentId: "skill-b08-04"),
  SkillTemplate(
      id: "skill-b08-19",
      name: "Осознанные перерывы в работе",
      category: "time-planning",
      parentId: "skill-b08-04"),
  SkillTemplate(
      id: "skill-b08-20",
      name: "Возврат к прерванной задаче",
      category: "time-planning",
      parentId: "skill-b08-04"),
  SkillTemplate(
      id: "skill-b08-21",
      name: "Подведение итогов недели",
      category: "time-planning",
      parentId: "skill-b08-05"),
  SkillTemplate(
      id: "skill-b08-22",
      name: "Пересмотр актуальности задач",
      category: "time-planning",
      parentId: "skill-b08-05"),
  SkillTemplate(
      id: "skill-b08-23",
      name: "Сравнение плана и выполненного",
      category: "time-planning",
      parentId: "skill-b08-05"),
  SkillTemplate(
      id: "skill-b08-24",
      name: "Выявление незавершённых дел",
      category: "time-planning",
      parentId: "skill-b08-05"),
  SkillTemplate(
      id: "skill-b08-25",
      name: "Уточнение будущих приоритетов",
      category: "time-planning",
      parentId: "skill-b08-05"),
  SkillTemplate(
      id: "skill-b09-01",
      name: "Финансовая грамотность",
      category: "financial-literacy",
      parentId: null),
  SkillTemplate(
      id: "skill-b09-02",
      name: "Личный бюджет",
      category: "financial-literacy",
      parentId: "skill-b09-01"),
  SkillTemplate(
      id: "skill-b09-03",
      name: "Финансовые документы",
      category: "financial-literacy",
      parentId: "skill-b09-01"),
  SkillTemplate(
      id: "skill-b09-04",
      name: "Основы накоплений",
      category: "financial-literacy",
      parentId: "skill-b09-01"),
  SkillTemplate(
      id: "skill-b09-05",
      name: "Безопасность финансовых операций",
      category: "financial-literacy",
      parentId: "skill-b09-01"),
  SkillTemplate(
      id: "skill-b09-06",
      name: "Учёт личных расходов",
      category: "financial-literacy",
      parentId: "skill-b09-02"),
  SkillTemplate(
      id: "skill-b09-07",
      name: "Выделение обязательных расходов",
      category: "financial-literacy",
      parentId: "skill-b09-02"),
  SkillTemplate(
      id: "skill-b09-08",
      name: "План непредвиденных затрат",
      category: "financial-literacy",
      parentId: "skill-b09-02"),
  SkillTemplate(
      id: "skill-b09-09",
      name: "Анализ категорий бюджета",
      category: "financial-literacy",
      parentId: "skill-b09-02"),
  SkillTemplate(
      id: "skill-b09-10",
      name: "Разбор отклонений бюджета",
      category: "financial-literacy",
      parentId: "skill-b09-02"),
  SkillTemplate(
      id: "skill-b09-11",
      name: "Чтение банковской выписки",
      category: "financial-literacy",
      parentId: "skill-b09-03"),
  SkillTemplate(
      id: "skill-b09-12",
      name: "Понимание платёжного чека",
      category: "financial-literacy",
      parentId: "skill-b09-03"),
  SkillTemplate(
      id: "skill-b09-13",
      name: "Чтение условий финансового договора",
      category: "financial-literacy",
      parentId: "skill-b09-03"),
  SkillTemplate(
      id: "skill-b09-14",
      name: "Понимание полной стоимости кредита",
      category: "financial-literacy",
      parentId: "skill-b09-03"),
  SkillTemplate(
      id: "skill-b09-15",
      name: "Распознавание финансовых комиссий",
      category: "financial-literacy",
      parentId: "skill-b09-03"),
  SkillTemplate(
      id: "skill-b09-16",
      name: "Формулирование финансовой цели",
      category: "financial-literacy",
      parentId: "skill-b09-04"),
  SkillTemplate(
      id: "skill-b09-17",
      name: "Планирование срока накоплений",
      category: "financial-literacy",
      parentId: "skill-b09-04"),
  SkillTemplate(
      id: "skill-b09-18",
      name: "Понимание процентной ставки",
      category: "financial-literacy",
      parentId: "skill-b09-04"),
  SkillTemplate(
      id: "skill-b09-19",
      name: "Различение номинальной и реальной стоимости",
      category: "financial-literacy",
      parentId: "skill-b09-04"),
  SkillTemplate(
      id: "skill-b09-20",
      name: "Понимание сложного процента",
      category: "financial-literacy",
      parentId: "skill-b09-04"),
  SkillTemplate(
      id: "skill-b09-21",
      name: "Распознавание финансового мошенничества",
      category: "financial-literacy",
      parentId: "skill-b09-05"),
  SkillTemplate(
      id: "skill-b09-22",
      name: "Проверка получателя перевода",
      category: "financial-literacy",
      parentId: "skill-b09-05"),
  SkillTemplate(
      id: "skill-b09-23",
      name: "Понимание принципа страхования вкладов",
      category: "financial-literacy",
      parentId: "skill-b09-05"),
  SkillTemplate(
      id: "skill-b09-24",
      name: "Защита платёжных данных",
      category: "financial-literacy",
      parentId: "skill-b09-05"),
  SkillTemplate(
      id: "skill-b09-25",
      name: "Оценка условий платной подписки",
      category: "financial-literacy",
      parentId: "skill-b09-05"),
  SkillTemplate(
      id: "skill-b10-01",
      name: "Общение и социальные навыки",
      category: "communication",
      parentId: null),
  SkillTemplate(
      id: "skill-b10-02",
      name: "Внимательное общение",
      category: "communication",
      parentId: "skill-b10-01"),
  SkillTemplate(
      id: "skill-b10-03",
      name: "Выражение мыслей",
      category: "communication",
      parentId: "skill-b10-01"),
  SkillTemplate(
      id: "skill-b10-04",
      name: "Совместная работа",
      category: "communication",
      parentId: "skill-b10-01"),
  SkillTemplate(
      id: "skill-b10-05",
      name: "Границы и разногласия",
      category: "communication",
      parentId: "skill-b10-01"),
  SkillTemplate(
      id: "skill-b10-06",
      name: "Активное слушание",
      category: "communication",
      parentId: "skill-b10-02"),
  SkillTemplate(
      id: "skill-b10-07",
      name: "Уточняющие вопросы",
      category: "communication",
      parentId: "skill-b10-02"),
  SkillTemplate(
      id: "skill-b10-08",
      name: "Перефразирование услышанного",
      category: "communication",
      parentId: "skill-b10-02"),
  SkillTemplate(
      id: "skill-b10-09",
      name: "Распознавание невербальных сигналов",
      category: "communication",
      parentId: "skill-b10-02"),
  SkillTemplate(
      id: "skill-b10-10",
      name: "Проверка взаимопонимания",
      category: "communication",
      parentId: "skill-b10-02"),
  SkillTemplate(
      id: "skill-b10-11",
      name: "Формулирование ясной просьбы",
      category: "communication",
      parentId: "skill-b10-03"),
  SkillTemplate(
      id: "skill-b10-12",
      name: "Объяснение своей позиции",
      category: "communication",
      parentId: "skill-b10-03"),
  SkillTemplate(
      id: "skill-b10-13",
      name: "Конструктивная обратная связь",
      category: "communication",
      parentId: "skill-b10-03"),
  SkillTemplate(
      id: "skill-b10-14",
      name: "Выражение благодарности",
      category: "communication",
      parentId: "skill-b10-03"),
  SkillTemplate(
      id: "skill-b10-15",
      name: "Описание личных потребностей",
      category: "communication",
      parentId: "skill-b10-03"),
  SkillTemplate(
      id: "skill-b10-16",
      name: "Согласование общей задачи",
      category: "communication",
      parentId: "skill-b10-04"),
  SkillTemplate(
      id: "skill-b10-17",
      name: "Распределение командных ролей",
      category: "communication",
      parentId: "skill-b10-04"),
  SkillTemplate(
      id: "skill-b10-18",
      name: "Уточнение договорённостей",
      category: "communication",
      parentId: "skill-b10-04"),
  SkillTemplate(
      id: "skill-b10-19",
      name: "Обсуждение командных решений",
      category: "communication",
      parentId: "skill-b10-04"),
  SkillTemplate(
      id: "skill-b10-20",
      name: "Поддержка участника команды",
      category: "communication",
      parentId: "skill-b10-04"),
  SkillTemplate(
      id: "skill-b10-21",
      name: "Обозначение личных границ",
      category: "communication",
      parentId: "skill-b10-05"),
  SkillTemplate(
      id: "skill-b10-22",
      name: "Уважительный отказ",
      category: "communication",
      parentId: "skill-b10-05"),
  SkillTemplate(
      id: "skill-b10-23",
      name: "Поиск взаимоприемлемого решения",
      category: "communication",
      parentId: "skill-b10-05"),
  SkillTemplate(
      id: "skill-b10-24",
      name: "Спокойное обсуждение разногласий",
      category: "communication",
      parentId: "skill-b10-05"),
  SkillTemplate(
      id: "skill-b10-25",
      name: "Завершение трудного разговора",
      category: "communication",
      parentId: "skill-b10-05"),
];
final _skillTemplateIndex = <String, SkillTemplate>{
  for (final template in skillTemplates) template.id: template
};
SkillTemplate? skillTemplateById(String id) => _skillTemplateIndex[id];
String? skillTemplateRootId(String id) => skillTemplateById(id)?.rootId;
