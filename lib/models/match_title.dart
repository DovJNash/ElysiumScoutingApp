/// The name of a match: "Qualification 12", "Practice 3", "SF 2-1".
String fullMatchTitle(String level, int set, int number) => switch (level) {
      'qm' => 'Qualification $number',
      'pm' => 'Practice $number',
      _ => '${level.toUpperCase()} $set-$number',
    };

/// The same where there is little room, under a bar: "Q12", "SF 2-1".
String shortMatchTitle(String level, int set, int number) => switch (level) {
      'qm' => 'Q$number',
      'pm' => 'P$number',
      _ => '${level.toUpperCase()} $set-$number',
    };
