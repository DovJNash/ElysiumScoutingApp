import 'dart:async';
import 'dart:convert';
import 'dart:io';

// It comes with flutter_test.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/ftc_data_service.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/network_gate.dart';
import 'package:frc_scouting_app/services/offline_bundle.dart';
import 'package:frc_scouting_app/services/saved_first.dart';
import 'package:frc_scouting_app/widgets/scout_match_picker.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

/// V3.1.2: connected to a Wi-Fi without internet, nothing keeps waiting.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Uri rpc(String name) =>
      Uri.parse('https://example.supabase.co/rest/v1/rpc/$name');
  final read = rpc('team_scouting_since');
  final write = rpc('submit_scouting');

  group('The network gate', () {
    /// The requests that went out; each is answered by its completer.
    late List<Completer<http.Response>> sent;
    late http.Client client;

    setUp(() {
      sent = [];
      client = OfflineAwareClient(MockClient((_) {
        final answer = Completer<http.Response>();
        sent.add(answer);
        return answer.future;
      }));
    });
    tearDown(NetworkGate.reset);

    /// On the time of the test; the gate has to be made on it too.
    void onFakeTime(void Function(FakeAsync time) run) => fakeAsync((time) {
          NetworkGate.reset();
          run(time);
        });

    /// What became of a request: null while it waits, then 'ok' or the error.
    Object? Function() ask(Uri url) {
      Object? result;
      client
          .post(url)
          .then<void>((_) => result = 'ok', onError: (Object e) => result = e);
      return () => result;
    }

    test('knows which requests only read', () {
      for (final name in [
        'team_scouting_since',
        'ftc_team_super_scouting_since',
        'team_pit_scouting',
        'my_match_assignments',
        'leader_event_assignments',
        'network_status',
        'scouting_forms_get',
        'admin_team_requests',
      ]) {
        expect(NetworkGate.isRead(rpc(name)), isTrue, reason: name);
      }
      expect(
        NetworkGate.isRead(
            Uri.parse('https://example.supabase.co/functions/v1/tba-proxy')),
        isTrue,
      );
      // A form, a picture or an assignment on its way is not given up.
      for (final name in [
        'submit_scouting',
        'submit_super_scouting',
        'submit_pit_scouting',
        'ftc_submit_scouting',
        'robot_photo_put',
        'pick_list_sync',
        'leader_edit_form',
        'leader_set_match_assignments',
        'leader_clear_match_assignments',
        'delete_scouting_record',
      ]) {
        expect(NetworkGate.isRead(rpc(name)), isFalse, reason: name);
      }
    });

    test('a slow outside website does not make the app offline', () {
      final outside =
          Uri.parse('https://example.supabase.co/functions/v1/tba-proxy');
      onFakeTime((time) {
        final result = ask(outside);
        time.elapse(const Duration(seconds: 11));
        expect(result(), isNull);
        time.elapse(const Duration(seconds: 2));
        expect(result(), isA<http.ClientException>());
        expect(NetworkGate.isOffline, isFalse);
        // A form is sent as always.
        final form = ask(write);
        time.flushMicrotasks();
        sent.last.complete(http.Response('[]', 200));
        time.flushMicrotasks();
        expect(form(), 'ok');
      });
    });

    test('one slow request does not stop the others', () {
      onFakeTime((time) {
        final slow = ask(write);
        time.elapse(const Duration(seconds: 19));
        final quick = ask(read);
        time.flushMicrotasks();
        sent.last.complete(http.Response('[]', 200));
        time.flushMicrotasks();
        expect(quick(), 'ok');
        final waiting = ask(read);
        time.elapse(const Duration(seconds: 2));
        expect(slow(), isA<http.ClientException>());
        expect(NetworkGate.isOffline, isFalse);
        expect(waiting(), isNull);
      });
    });

    test('a table read without internet fails at once', () async {
      NetworkGate.reset();
      var requests = 0;
      final server = SupabaseClient(
        'https://example.supabase.co',
        'key',
        httpClient: OfflineAwareClient(MockClient((_) async {
          requests++;
          throw http.ClientException('Failed to fetch');
        })),
      );
      addTearDown(server.dispose);
      final time = Stopwatch()..start();
      await expectLater(
        server.from('competitions').select('id').retry(enabled: false),
        throwsA(anything),
      );
      expect(requests, 1);
      expect(time.elapsed, lessThan(const Duration(milliseconds: 900)));

      // Every table read of the app does this.
      for (final file in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        final code = file.readAsStringSync();
        expect(
          RegExp(r'\.retry\(enabled: false\)').allMatches(code).length,
          RegExp(r"\.from\('").allMatches(code).length,
          reason: file.path,
        );
      }
    });

    test('reading a table is given up too', () {
      final table =
          Uri.parse('https://example.supabase.co/rest/v1/competitions');
      expect(NetworkGate.isRead(table, method: 'GET'), isTrue);
      expect(NetworkGate.isRead(table), isFalse);
    });

    test('a read gives up after 6 seconds without any answer', () {
      onFakeTime((time) {
        final result = ask(read);
        time.elapse(const Duration(milliseconds: 5900));
        expect(result(), isNull);
        time.elapse(const Duration(milliseconds: 200));
        expect(result(), isA<http.ClientException>());
        expect(NetworkGate.isOffline, isTrue);
        // The next one does not even go out.
        final next = ask(read);
        time.flushMicrotasks();
        expect(next(), isA<OfflineException>());
        expect(sent, hasLength(1));
      });
    });

    test('all waiting reads stop together, a form goes on', () {
      onFakeTime((time) {
        final form = ask(write);
        final first = ask(read);
        time.elapse(const Duration(seconds: 3));
        final second = ask(read);
        time.elapse(const Duration(milliseconds: 3100));
        expect(first(), isA<http.ClientException>());
        expect(second(), isA<OfflineException>(), reason: 'after 3 s only');
        expect(form(), isNull);

        sent.first.complete(http.Response('[]', 200));
        time.flushMicrotasks();
        expect(form(), 'ok');
        expect(NetworkGate.isOffline, isFalse);
      });
    });

    test('a form gets 20 seconds', () {
      onFakeTime((time) {
        final form = ask(write);
        time.elapse(const Duration(milliseconds: 19900));
        expect(form(), isNull);
        time.elapse(const Duration(milliseconds: 200));
        expect(form(), isA<http.ClientException>());
        expect(NetworkGate.isOffline, isTrue);
      });
    });

    test('a slow answer is waited for while others arrive', () {
      onFakeTime((time) {
        final slow = ask(read), never = ask(read), quick = ask(read);
        time.elapse(const Duration(seconds: 1));
        sent[2].complete(http.Response('[]', 200));
        time.flushMicrotasks();
        expect(quick(), 'ok');
        time.elapse(const Duration(seconds: 9));
        expect(slow(), isNull);
        sent[0].complete(http.Response('[]', 200));
        time.flushMicrotasks();
        expect(slow(), 'ok');
        // But not for ever.
        time.elapse(const Duration(milliseconds: 9900));
        expect(never(), isNull);
        time.elapse(const Duration(milliseconds: 200));
        expect(never(), isA<http.ClientException>());
      });
    });

    test('an answer that comes too late still opens the gate', () {
      onFakeTime((time) {
        ask(read);
        time.elapse(const Duration(seconds: 7));
        expect(NetworkGate.isOffline, isTrue);
        sent.single.complete(http.Response('[]', 200));
        time.flushMicrotasks();
        expect(NetworkGate.isOffline, isFalse);
      });
    });

    test('while one request tries again, the others fail at once', () {
      onFakeTime((time) {
        NetworkGate.reportFailure();
        Object? login;
        NetworkGate.tryNow(() => client.post(write)).then((_) => login = 'ok');
        time.flushMicrotasks();
        final other = ask(read);
        time.flushMicrotasks();
        expect(other(), isA<OfflineException>());
        expect(sent, hasLength(1));

        sent.single.complete(http.Response('[]', 200));
        time.flushMicrotasks();
        expect(login, 'ok');
        ask(read);
        time.flushMicrotasks();
        expect(sent, hasLength(2), reason: 'the internet is back');
        sent.last.complete(http.Response('[]', 200));
        time.flushMicrotasks();
      });
    });
  });

  group('freshOrSaved', () {
    Future<List<int>> after(int seconds, List<int> answer) =>
        Future.delayed(Duration(seconds: seconds), () => answer);

    List<int>? at(
        FakeAsync time, int seconds, Future<List<int>> Function() run) {
      List<int>? result;
      run().then((r) => result = r);
      time.elapse(Duration(seconds: seconds));
      return result;
    }

    test('takes the newest when it comes quickly', () {
      fakeAsync((time) {
        expect(at(time, 1, () => freshOrSaved(after(1, [2]), () async => [1])),
            [2]);
      });
    });

    test('takes the saved data after 2 seconds', () {
      fakeAsync((time) {
        expect(at(time, 2, () => freshOrSaved(after(9, [2]), () async => [1])),
            [1]);
        time.elapse(const Duration(seconds: 9));
      });
    });

    test('waits when nothing is saved', () {
      fakeAsync((time) {
        List<int>? result;
        freshOrSaved(after(5, [2]), () async => <int>[])
            .then((r) => result = r);
        time.elapse(const Duration(seconds: 4));
        expect(result, isNull);
        time.elapse(const Duration(seconds: 1));
        expect(result, [2]);
      });
    });

    test('the screen still gets the newest when it comes late', () {
      fakeAsync((time) {
        List<int>? late;
        Future<List<int>> run() => freshOrSaved(
              after(5, [2]),
              () async => [1],
              onLate: (fresh) => late = fresh,
            );
        expect(at(time, 2, run), [1]);
        expect(late, isNull);
        time.elapse(const Duration(seconds: 3));
        expect(late, [2]);
      });
    });

    test('an error after the saved data was used is quiet', () {
      fakeAsync((time) {
        final failing = Future<List<int>>.delayed(
            const Duration(seconds: 5), () => throw StateError('late'));
        expect(at(time, 2, () => freshOrSaved(failing, () async => [1])), [1]);
        time.elapse(const Duration(seconds: 5));
      });
    });
  });

  testWidgets('the saved matches can be picked while the server is silent',
      (tester) async {
    const meet = '2627-ILSOM1';
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({
        'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(
          const UserModel(
            id: 'me',
            name: 'Noa',
            role: UserRole.scouter,
            teamNumber: 18735,
            program: Program.ftc,
          ).toMap(),
        ),
      });
      await LocaleService.instance.setLocale(const Locale('en'));
      OfflineBundle.debugSet(null);
      await AuthService.instance.restoreSession();
    });
    FtcDataService.debugAnswer = (_) => Completer<Object?>().future;
    addTearDown(() => FtcDataService.debugAnswer = null);
    Widget picker(String event) => MaterialApp(
          home: Scaffold(
            body: ScoutMatchPicker(
              competition: CompetitionInfo(id: event, name: 'Meet', teams: []),
              onPick: (_, __) {},
              onManual: () {},
            ),
          ),
        );
    await tester.pumpWidget(picker(meet));
    // A busy computer needs longer to read the saved file.
    for (var i = 0;
        i < 500 && find.text('Qualification 1').evaluate().isEmpty;
        i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(find.text('Qualification 1'), findsOneWidget);
    // The matches of one event are never offered for another.
    await tester.pumpWidget(picker('2627-ILNONE'));
    expect(find.text('Qualification 1'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  /// Without a file in this list the website cannot show it offline.
  test('the website saves every bundled file for offline use', () {
    final worker = File('web/offline_sw.js').readAsStringSync();
    final list = RegExp(r'const SHELL = \[(.*?)\n\];', dotAll: true)
        .firstMatch(worker)!
        .group(1)!;
    final saved = {
      for (final m
          in RegExp(r"^\s*'([^']+)',", multiLine: true).allMatches(list))
        m.group(1)!,
    };

    // The assets and the fonts of pubspec.yaml. A folder means its files, not
    // the ones in the folders inside it.
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final bundled = <String>[
      for (final m
          in RegExp(r'^\s*- (?:asset: )?(assets/\S+)\s*$', multiLine: true)
              .allMatches(pubspec))
        if (m.group(1)! case final path when path.endsWith('/'))
          for (final file in Directory(path).listSync().whereType<File>())
            '$path${file.uri.pathSegments.last}'
        else
          m.group(1)!,
    ];
    for (final part in ['forms/', 'images/', 'offline/avatars/', 'fonts/']) {
      expect(bundled.where((f) => f.startsWith('assets/$part')), isNotEmpty,
          reason: part);
    }
    expect(bundled, contains('assets/competitions.json'));
    expect(
      [
        for (final file in bundled)
          if (!saved.contains('assets/$file')) file,
      ],
      isEmpty,
      reason: 'add them to SHELL in web/offline_sw.js',
    );
    // And nothing that is gone.
    expect(
      [
        for (final path in saved)
          if (path.startsWith('assets/assets/') &&
              !bundled.contains(path.substring('assets/'.length)))
            path,
      ],
      isEmpty,
    );
  });
}
