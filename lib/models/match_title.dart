/// The name of a match: "Qualification 12", "Practice 3", "SF 2-1".
String fullMatchTitle(String level, int set, int number) => switch (level) {
      'qm' => 'Qualification $number',
      'pm' => 'Practice $number',
      _ => '${level.toUpperCase()} $set-$number',
    };
