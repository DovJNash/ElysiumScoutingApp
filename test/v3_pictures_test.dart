import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/services/auto_assign.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/match_assignment_service.dart';
import 'package:frc_scouting_app/services/picture_saver.dart';
import 'package:frc_scouting_app/services/table_picture.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/widgets/shift_grid.dart';
import 'package:frc_scouting_app/widgets/shift_pictures.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// V3: the assignments and the breaks as pictures. An example of each is
/// written to build/v3/.
const event = CompetitionInfo(
  id: '2027isde1',
  name: 'ISR District Event #1',
  teams: [],
);

const names = [
  'נועה כהן', 'איתי לוי', 'מאיה פרץ', 'Daniel Mizrahi', 'יובל ביטון', //
  'תמר אברהם', 'עומר פרידמן', 'שירה דהן', 'אורי אזולאי', 'רוני גבאי',
  'ליאור חדד', 'אלה שפירא', 'גיא רוזן', 'מיכל קליין', 'אדם וייס',
  'הילה ברק', 'נדב שלום', 'Emma Levin', 'רועי טל', 'ענבר גולן',
  'עידו נחום', 'יעל שגב', 'אסף מור', 'דנה אלון',
];

const robots = [
  1937, 1690, 2230, 5951, 4590, 3075, 1574, 2096, 5635, 6738, 3339, 4320, //
  1577, 2630, 5990, 6740, 7177, 9303,
];

List<TbaMatch> quals(int count, {int perSide = 3}) => [
      for (var n = 1; n <= count; n++)
        TbaMatch(
          key: '${event.id}_qm$n',
          competitionKey: event.id,
          matchLevel: 'qm',
          matchNumber: n,
          setNumber: 1,
          redTeams: [
            for (var i = 0; i < perSide; i++)
              robots[(n * 5 + i) % robots.length],
          ],
          blueTeams: [
            for (var i = 0; i < perSide; i++)
              robots[(n * 5 + perSide + i) % robots.length],
          ],
          scheduledAt: DateTime(2027, 3, 8, 9).add(Duration(minutes: 8 * n)),
          redScore: null,
          blueScore: null,
        ),
    ];

final people = [
  for (final (i, name) in names.indexed)
    TeamMember(id: 'p$i', name: name, role: i < 6 ? 'Strategy' : 'Scouter'),
];

/// As the app assigns them: shifts of 5 matches and a break of 2.
List<PlannedAssignment> planOf(List<TbaMatch> matches) => AutoAssign.plan(
      competitionId: event.id,
      matches: matches,
      members: people,
      existing: const [],
      shiftLength: 5,
      breakLength: 2,
    ).added;

TablePicture shifts(List<TbaMatch> matches) {
  final plan = planOf(matches);
  return assignmentsPicture(
    competition: event,
    matches: matches,
    scouts: (match, robot) => [
      for (final a in plan)
        if (a.assignment.matchNumber == match.matchNumber &&
            a.assignment.teamNumber == robot)
          (name: a.member.name, isSuper: a.assignment.isSuper),
    ],
    others: (_) => const [],
  );
}

TablePicture breaks(List<TbaMatch> matches) {
  final cells = <String, Map<String, String>>{};
  for (final a in planOf(matches)) {
    (cells[a.member.id] ??= {})[a.assignment.matchKey] = a.assignment.kind;
  }
  return breaksPicture(
    competition: event,
    matches: matches,
    members: people,
    cells: cells,
  );
}

Future<ui.Image> decode(Uint8List png) async =>
    (await (await ui.instantiateImageCodec(png)).getNextFrame()).image;

/// The part of the pixels that is not white, in the box (as shares of 1).
Future<double> ink(ui.Image image, Rect box) async {
  final data = (await image.toByteData())!;
  var dark = 0, all = 0;
  for (var y = (box.top * image.height).floor();
      y < (box.bottom * image.height).floor();
      y += 2) {
    for (var x = (box.left * image.width).floor();
        x < (box.right * image.width).floor();
        x += 2) {
      all++;
      if (data.getUint8((y * image.width + x) * 4 + 1) < 200) dark++;
    }
  }
  return dark / all;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final rubik = FontLoader('Rubik');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      rubik.addFont(File('assets/fonts/rubik/Rubik-$weight.ttf')
          .readAsBytes()
          .then(ByteData.sublistView));
    }
    await rubik.load();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('he'));
  });
  tearDown(() => PictureSaver.debugSave = null);

  /// Every picture can be opened by a phone and has text all the way down.
  Future<void> check(List<Uint8List> pictures) async {
    for (final png in pictures) {
      final image = await decode(png);
      expect(image.width, inInclusiveRange(1000, TablePicture.maxSide));
      expect(image.height, inInclusiveRange(300, TablePicture.maxSide));
      expect(await ink(image, const Rect.fromLTRB(0, 0, 1, .15)),
          greaterThan(.005));
      expect(await ink(image, const Rect.fromLTRB(0, .8, 1, 1)),
          greaterThan(.005));
      image.dispose();
    }
  }

  void write(String name, List<Uint8List> pictures) {
    Directory('build/v3').createSync(recursive: true);
    for (final (i, png) in pictures.indexed) {
      File('build/v3/$name${pictures.length > 1 ? ' ${i + 1}' : ''}.png')
          .writeAsBytesSync(png);
    }
  }

  testWidgets('60 matches and 24 people, in Hebrew', (tester) async {
    await tester.runAsync(() async {
      final a = await shifts(quals(60)).draw();
      await check(a);
      write('Elysium shifts 2027isde1', a);
      final b = await breaks(quals(60)).draw();
      expect(b, hasLength(1));
      await check(b);
      write('Elysium breaks 2027isde1', b);

      // Right to left: the match titles are at the right edge.
      final image = await decode(a.first);
      expect(await ink(image, const Rect.fromLTRB(.9, .2, .98, .9)),
          greaterThan(.01));
    });
  });

  testWidgets('80 matches, in English and for FTC', (tester) async {
    await LocaleService.instance.setLocale(const Locale('en'));
    await tester.runAsync(() async {
      final a = await shifts(quals(80)).draw();
      await check(a);
      write('english shifts', a);
      await check(await shifts(quals(80, perSide: 2)).draw());
      await check(await breaks(quals(80)).draw());
    });
  });

  test('every match and every person is in the table', () {
    final matches = quals(60);
    final a = shifts(matches), b = breaks(matches);
    expect(a.columns.length, 7);
    expect(a.rows.length, 60);
    expect(a.rows.every((row) => row.length == 7), isTrue);
    expect(b.rows.length, 24);
    for (final (i, row) in b.rows.indexed) {
      expect(row.first.toPlainText(), contains(names[i]));
    }
  });

  test('breaks are written as numbers of matches', () {
    final matches = quals(10);
    String key(int n) => MatchAssignment.matchKeyOf('qm', 1, n);
    expect(
      ShiftGrid.breakNumbers(matches, {
        for (final n in [1, 2, 3, 6, 7, 9]) key(n): 'scouting',
      }),
      ['\u20664\u20135\u2069', '\u20668\u2069', '\u206610\u2069'],
    );
    expect(ShiftGrid.breakNumbers(matches, null), ['\u20661\u201310\u2069']);
  });

  test('several pictures are numbered', () async {
    final saved = <String>[];
    PictureSaver.debugSave = (name, bytes) async => saved.add(name);
    await PictureSaver.save('Elysium shifts x', [Uint8List(1)]);
    await PictureSaver.save('Elysium breaks x', [Uint8List(1), Uint8List(1)]);
    expect(saved,
        ['Elysium shifts x', 'Elysium breaks x 1', 'Elysium breaks x 2']);
  });
}
