/// Form schemas, step titles and option lists. Edit this file when the game
/// changes - no screen code needs to be touched.
class ScoutingFormConfig {
  /// Image used by the Pre-Match starting-position picker.
  static const String startFieldImage =
      'assets/images/start_position_field.png';
  static const double startFieldImageWidth = 1010;
  static const double startFieldImageHeight = 1557;

  /// Tappable areas of [startFieldImage] (pixels of that image). The names
  /// are the labels printed on the image and are what gets stored.
  static const List<StartZone> startZones = [
    StartZone('Right Trench', 80, 90, 233, 367),
    StartZone('Right Bump', 228, 370, 355, 624),
    StartZone('Hub', 231, 630, 357, 887),
    StartZone('Left Bump', 228, 893, 357, 1148),
    StartZone('Left Trench', 80, 1152, 237, 1446),
  ];

  static List<String> get startPositions =>
      startZones.map((zone) => zone.name).toList();

  /// Where the robot can collect balls (Autonomous and Teleop).
  static const List<String> collectSources = [
    'Alliance Zone',
    'Neutral Zone',
    // The other alliance's zone (V1.4.7).
    'Opponent Alliance Zone',
    'Outpost',
    'Depot',
  ];

  static const List<String> climbLevels = ['L1', 'L2', 'L3'];

  /// What a robot can do while its alliance is inactive (several can be
  /// picked, except [inactiveNothing]).
  static const List<String> inactiveActions = [
    'Defense',
    'Delivery',
    'Collected balls',
    inactiveNothing,
  ];
  static const String inactiveNothing = 'Nothing';

  /// Counter buttons for "how many balls" questions (besides +1 / -1).
  static const List<int> ballDeltas = [-10, -5, 5, 10];

  static const String sequenceWon =
      'Transition, Inactive, Active, Inactive, Active, Endgame';
  static const String sequenceLost =
      'Transition, Active, Inactive, Active, Inactive, Endgame';

  /// "How well was the robot driven?" 1..5 (V1.4.7).
  static const List<String> driverSkillDescriptions = [
    'Poor: hard to control, often stuck, hits robots and field elements.',
    'Below average: slow and hesitant, many wasted movements.',
    'Average: gets the job done, some hesitation and missed lines.',
    'Good: smooth and confident, quick lines, avoids traffic and defense.',
    'Excellent: precise and fast under pressure, always in the right place.',
  ];

  /// "Did the robot commit any fouls?"
  static const List<String> foulAnswers = ['Yes', 'No', 'Unsure'];

  static const List<String> exitPaths = [
    'Left trench',
    'Left bump',
    'Hub',
    'Right bump',
    'Right trench',
    'None',
  ];

  static const List<String> stepTitles = [
    '1. Pre-Match',
    '2. Autonomous',
    '3. Teleop + Endgame',
  ];

  static const int minRating = 0;
  static const int maxRating = 10;

  static const List<String> speedDescriptions = [
    'Over 6 seconds per fuel from first contact to secured; frequent misses or driver resets.',
    '5–6 seconds per fuel; usually needs a pause or reposition before the next pickup.',
    '4–5 seconds per fuel; pickup succeeds, but the robot often slows its route.',
    '3–4 seconds per fuel; steady pickup with occasional hesitation or a missed piece.',
    '2–3 seconds per fuel; consistent pickup while maintaining a controlled route.',
    '1.5–2 seconds per fuel; quick pickup with only brief alignment corrections.',
    '1–1.5 seconds per fuel; fast pickup with little interruption to the cycle.',
    '0.75–1 second per fuel; very rapid pickup, usually without stopping.',
    '0.5–0.75 seconds per fuel; near-continuous intake with rare hesitation.',
    'Under 0.5 seconds per fuel; fuel is secured almost immediately on contact.',
  ];

  static const List<String> performanceDescriptions = [
    'No useful teleop contribution; no reliable scoring or field task was observed.',
    'Very limited contribution; one task was attempted but repeatedly interrupted.',
    'Completes a few isolated actions; most cycles are slow, incomplete, or unreliable.',
    'Contributes intermittently; completes some cycles but has noticeable downtime.',
    'Completes the basic role at an average pace; several cycles succeed with some errors.',
    'Completes most cycles reliably; downtime and missed actions are limited.',
    'Maintains a strong pace; scoring or support actions are consistently completed.',
    'Sustains high output; transitions are efficient and failures are uncommon.',
    'Near-continuous contribution; almost every planned cycle or task is completed.',
    'Exceptional full-period impact; fast, reliable cycles with virtually no wasted time.',
  ];

  static const List<String> fivePointDescriptions = [
    'No effective result; the action rarely changes the play or is repeatedly unsuccessful.',
    'Limited effect; the action works occasionally but is often late or incomplete.',
    'Moderate result; the action usually works, with clear gaps in timing or consistency.',
    'Strong result; the action is effective and consistent, with only minor misses.',
    'Excellent result; the action is consistently effective and has a clear impact.',
  ];

  static const List<String> fuelRangeDescriptions = [
    '0–19 fuels; use this lowest band for roughly 10 or fewer.',
    '20–49 fuels (20+).',
    '50–74 fuels (50+).',
    '75–99 fuels.',
    '100–124 fuels.',
    '125–149 fuels.',
    '150–174 fuels.',
    '175–199 fuels.',
    '200–224 fuels.',
    '225–249 fuels.',
    '250 or more fuels.',
  ];

  static const List<String> accuracyDescriptions = [
    'Under 20% of attempted shots score; count only observed attempts, not passes.',
    '20–39% score; fewer than two in five observed attempts reach the target.',
    '40–59% score; roughly half of observed attempts reach the target.',
    '60–79% score; most observed attempts reach the target, with occasional misses.',
    '80–100% score; at least four in five observed attempts reach the target.',
  ];

  static const List<String> defenseDescriptions = [
    'No observable scoring delay; opponents continue their route without adjustment.',
    'Brief disruption under 10 seconds; an opponent adjusts once but quickly recovers.',
    'Moderate disruption for 10–19 seconds; at least one opponent cycle is slowed.',
    'Strong disruption for 20–29 seconds; repeated blocking or redirection is visible.',
    'Sustained disruption for 30 seconds or more; opposing scoring is repeatedly delayed.',
  ];

  static const List<String> defenseResilienceDescriptions = [
    'Cannot complete a scoring route while defended; repeatedly stopped or displaced.',
    'Completes fewer than one in four routes under defense; frequent resets are needed.',
    'Completes about half of routes under defense; often finds a workable alternate lane.',
    'Completes at least three in four routes under defense; rarely loses possession.',
    'Maintains normal scoring through defense; adapts routes with no meaningful delay.',
  ];

  static String fuelDescription(int band) =>
      fuelRangeDescriptions[band.clamp(0, maxRating).toInt()];

  static const List<int> fuelBandMidpoints = [
    10,
    35,
    62,
    87,
    112,
    137,
    162,
    187,
    212,
    237,
    275,
  ];

  static int estimatedFuelCount(int band) =>
      fuelBandMidpoints[band.clamp(0, maxRating).toInt()];

  static String cycleDescription(int count) =>
      '$count ${count == 1 ? 'cycle' : 'cycles'} completed';
}

/// A tappable rectangle on the Pre-Match field image, in image pixels.
class StartZone {
  final String name;
  final double left;
  final double top;
  final double right;
  final double bottom;

  const StartZone(this.name, this.left, this.top, this.right, this.bottom);
}

class SuperScoutingFieldSchema {
  final String key;
  final String label;
  final String hint;
  final int maxLines;

  const SuperScoutingFieldSchema({
    required this.key,
    required this.label,
    required this.hint,
    this.maxLines = 2,
  });
}

/// 1-5 slider descriptions of the Super Scouting form (V5).
class SuperScoutingV5Config {
  static const List<String> bpsDescriptions = [
    'Slow: about 2–5 balls per second.',
    'Moderate: about 5–8 balls per second.',
    'Good: about 8–11 balls per second.',
    'Fast: about 11–14 balls per second.',
    'Very fast: 14 or more balls per second.',
  ];

  /// Middle of each BPS band, used for the team averages.
  static const List<double> bpsMidpoints = [3.5, 6.5, 9.5, 12.5, 15];

  static const List<String> accuracyDescriptions = [
    'Rarely scores: most shots miss (under about 20% go in).',
    'Low accuracy: about 20–40% of the shots go in.',
    'Mixed: about 40–60% of the shots go in.',
    'Good: about 60–80% of the shots go in.',
    'Excellent: more than 80% of the shots go in.',
  ];

  /// Share of shots that miss for each accuracy level (team averages).
  static const List<int> missPercents = [90, 70, 50, 30, 10];

  static const List<String> movingShotDescriptions = [
    'Cannot shoot while moving: it has to stop first.',
    'Tries to shoot while moving but almost always misses.',
    'Hits some shots while driving slowly.',
    'Reliable shots while driving at a moderate speed.',
    'Accurate even while driving at full speed.',
  ];

  static const List<String> collectionDescriptions = [
    'Very slow: takes a long time to pick up even a few balls.',
    'Slow: needs several seconds and good positioning to fill up.',
    'Average: picks balls up steadily without losing much time.',
    'Fast: fills up quickly while driving through the balls.',
    'Very fast: picks up a full load almost instantly.',
  ];

  static const List<String> drivingDescriptions = [
    'Struggles to drive: slow, loses control or collides often.',
    'Shaky: gets where it needs to but wastes time and makes mistakes.',
    'Solid: drives its routes without major mistakes.',
    'Good: smooth, quick and avoids contact well.',
    'Excellent: precise, fast and confident even under pressure.',
  ];
}

/// How a Pit Scouting question is answered.
enum PitFieldKind {
  /// Digits only.
  number,

  /// One short line.
  text,

  /// A short paragraph.
  paragraph,

  /// Choose one of [PitScoutingFieldSchema.options].
  single,

  /// Choose any of [PitScoutingFieldSchema.options].
  multi,

  /// Can / cannot (stored as Yes / No).
  toggle,
}

class PitScoutingFieldSchema {
  final String key;
  final String label;
  final String hint;
  final PitFieldKind kind;
  final List<String> options;

  /// The question is only asked when the answer of [showWhenKey] is
  /// [showWhenValue] (e.g. the swerve type only for a swerve drive). Without
  /// [showWhenValue] it is asked as soon as [showWhenKey] has any answer.
  final String? showWhenKey;
  final String? showWhenValue;

  /// The form cannot be sent while this question is asked and empty.
  final bool required;

  const PitScoutingFieldSchema(
    this.key,
    this.label,
    this.kind, {
    this.hint = '',
    this.options = const [],
    this.showWhenKey,
    this.showWhenValue,
    this.required = false,
  });
}

/// Pit Scouting form (V5). Answers are stored as text: a choice is its name,
/// several choices are joined with ", ", a toggle is Yes / No.
class PitScoutingV5Config {
  /// The option that excludes every other one in a multiple choice question.
  static const String none = 'Nothing';

  /// V1.5 pit visit after "Send to Pit Scouting": the match it was about
  /// and the answer to "What malfunctioned on the robot during it?".
  static const String visitMatchKey = 'visitMatch';
  static const String malfunctionKey = 'malfunction';
  static const List<String> visitKeys = [visitMatchKey, malfunctionKey];

  static const List<PitScoutingFieldSchema> fields = [
    PitScoutingFieldSchema(
      'driveType',
      'Drive type',
      PitFieldKind.single,
      options: ['Tank', 'Swerve'],
    ),
    PitScoutingFieldSchema(
      'swerveType',
      'Which swerve type?',
      PitFieldKind.text,
      hint: 'Module or brand, for example MK4i, MAXSwerve...',
      showWhenKey: 'driveType',
      showWhenValue: 'Swerve',
    ),
    PitScoutingFieldSchema(
      'driveMotors',
      'Drive motors',
      PitFieldKind.multi,
      options: ['Kraken', 'NEO', 'Falcon'],
    ),
    PitScoutingFieldSchema(
      'intakeLocations',
      'Intake locations',
      PitFieldKind.multi,
      options: ['Floor', 'Depot', 'Outpost'],
    ),
    PitScoutingFieldSchema(
      'shooterType',
      'Shooter type',
      PitFieldKind.single,
      options: ['Single', 'Double', 'Wide', 'Turret'],
    ),
    PitScoutingFieldSchema(
      'shooterKind',
      'What kind exactly?',
      PitFieldKind.text,
      hint: 'For example: double turret, double shooter...',
      showWhenKey: 'shooterType',
    ),
    PitScoutingFieldSchema(
      'conveyance',
      'Conveyance / transport mechanism',
      PitFieldKind.single,
      options: ['Spindle', 'Rollers', 'Belts'],
    ),
    PitScoutingFieldSchema(
      'conveyanceDetails',
      'Conveyance details',
      PitFieldKind.paragraph,
      hint: 'Other mechanisms, how it is built...',
    ),
    PitScoutingFieldSchema(
      'ballsInContainer',
      'Number of balls in the container',
      PitFieldKind.number,
    ),
    PitScoutingFieldSchema(
      'bps',
      'BPS (balls per second)',
      PitFieldKind.paragraph,
      hint: 'How fast the robot shoots, burst and sustained...',
    ),
    PitScoutingFieldSchema(
      'accuracyDistance',
      'Shooting accuracy: distance',
      PitFieldKind.paragraph,
      hint:
          'From which distances it shoots, and how accurate it is from each...',
    ),
    PitScoutingFieldSchema(
      'accuracyMoving',
      'Shooting accuracy: while moving',
      PitFieldKind.paragraph,
      hint: 'Whether it shoots while driving, and how accurate it is...',
    ),
    PitScoutingFieldSchema(
      'climbing',
      'Climbing (which stages)',
      PitFieldKind.multi,
      options: ['Nothing', 'L1', 'L2', 'L3'],
    ),
    PitScoutingFieldSchema(
      'crossBump',
      'Can cross the bump',
      PitFieldKind.toggle,
    ),
    PitScoutingFieldSchema(
      'crossTrench',
      'Can pass under the trench',
      PitFieldKind.toggle,
    ),
    PitScoutingFieldSchema(
      'autonomous',
      'Autonomous type',
      PitFieldKind.paragraph,
      hint: 'Describe the autonomous routines, paths and reliability...',
    ),
  ];

  /// Questions of the first V5 form that no longer exist. They are only shown
  /// for forms that were already filled in.
  static const List<PitScoutingFieldSchema> legacyFields = [
    PitScoutingFieldSchema(
      'accuracy',
      'Shooting accuracy',
      PitFieldKind.paragraph,
    ),
    PitScoutingFieldSchema(
      'crossing',
      'Crossing the bump / trench',
      PitFieldKind.paragraph,
    ),
  ];
}

class SuperScoutingFormConfig {
  static const List<SuperScoutingFieldSchema> fields = [
    SuperScoutingFieldSchema(
      key: 'auto',
      label: 'Autonomous Operation & Routine',
      hint: 'Paths, game pieces scored, reliability, disruption...',
      maxLines: 3,
    ),
    SuperScoutingFieldSchema(
      key: 'autoExitPath',
      label: 'Autonomous Exit Path',
      hint: 'Left trench, left bump, hub, right bump, right trench, or none',
      maxLines: 1,
    ),
    SuperScoutingFieldSchema(
      key: 'bps',
      label: 'Estimated Shooting Rate (Balls Per Second)',
      hint: 'e.g., 2.5 BPS burst / 1.8 BPS sustained',
      maxLines: 1,
    ),
    SuperScoutingFieldSchema(
      key: 'shootingLimits',
      label: 'Shooting Mechanics & Capabilities',
      hint: 'Fixed angle, turret, adjustable hood, range limits...',
    ),
    SuperScoutingFieldSchema(
      key: 'missPercent',
      label: 'Percentage of Missed Shots (%)',
      hint: 'e.g., ~15% overall, struggles from far distance',
      maxLines: 1,
    ),
    SuperScoutingFieldSchema(
      key: 'intakeSpeed',
      label: 'Fuel Passing / Alliance Zone Mechanism',
      hint: 'Over-bumper vs under-bumper, speed of pickup...',
    ),
    SuperScoutingFieldSchema(
      key: 'RobotCap',
      label: 'Robot Storage Capacity',
      hint: 'e.g., Holds up to 5 game pieces comfortably',
      maxLines: 1,
    ),
    SuperScoutingFieldSchema(
      key: 'robotLimits',
      label: 'Robot Limitations / Constraints',
      hint: 'Brownouts, tipping risk, slow recovery, fragile parts...',
    ),
    SuperScoutingFieldSchema(
      key: 'driverSkills',
      label: 'Driver Skill Assessment (Strengths & Weaknesses)',
      hint: 'Spatial awareness, evading defense, alignment precision...',
    ),
    SuperScoutingFieldSchema(
      key: 'penalties',
      label: 'Penalties & Foul Tendencies',
      hint: 'Pinning, frame perimeter, contact fouls...',
    ),
    SuperScoutingFieldSchema(
      key: 'bumpSpeed',
      label: 'Speed When Crossing the "Bump"',
      hint: 'Full speed, slows down, or avoids the bump...',
      maxLines: 1,
    ),
    SuperScoutingFieldSchema(
      key: 'DriverTechnique',
      label: 'Preferred Driving Techniques / Methods',
      hint: 'Field-centric swerve, herding, cycling lanes...',
    ),
    SuperScoutingFieldSchema(
      key: 'defenceStyle',
      label: 'Defensive Style',
      hint: 'Zone denial, lane blocking, pinning timing, or pure scorer...',
    ),
    SuperScoutingFieldSchema(
      key: 'shootingWhileMoving',
      label: 'Shooting While Moving',
      hint: 'Can the robot shoot while driving? Describe accuracy and limits.',
    ),
    SuperScoutingFieldSchema(
      key: 'climbCapability',
      label: 'Climb Capability',
      hint: 'Expected climb level, reliability, and time required.',
    ),
  ];
}
