import 'package:flutter_test/flutter_test.dart';
import 'package:neurohelp/core/ai/ai_client.dart';
import 'package:neurohelp/core/ai/data/layered_ai_client.dart';

/// Eine Stufe, die man vorher einstellt.
class _Stage implements AiClient {
  _Stage(this.label, {this.answer, this.failWith, bool enabled = true})
    : _enabled = enabled;

  final String label;
  final String? answer;
  final String? failWith;

  bool _enabled;
  int calls = 0;

  @override
  bool get isEnabled => _enabled;

  @override
  void setEnabled({required bool enabled}) => _enabled = enabled;

  @override
  Future<void> probe() async {
    await run(AiTask.answerHelp, input: 'test');
  }

  @override
  Future<String> run(
    AiTask task, {
    required String input,
    AiTone tone = AiTone.locker,
  }) async {
    calls++;
    final reason = failWith;
    if (reason != null) throw AiUnavailableException(reason);
    return answer!;
  }
}

/// Ein eigener Zugang des Users.
class _Own extends _Stage implements OwnAiClient {
  _Own({super.answer, super.failWith, super.enabled, this.isConnected = true})
    : super('eigener Zugang');

  @override
  final bool isConnected;
}

/// Der Merksatz aus dem Konzept: **Der Text wechselt nie ungefragt den
/// Empfänger.** Still weiter geht es nur unter den mitgebrachten Stufen.
void main() {
  group('Eigener Zugang', () {
    test('antwortet allein', () async {
      final eigen = _Own(answer: 'Von dir');
      final standard = _Stage('Standard', answer: 'Von uns');
      final client = LayeredAiClient([standard], own: [eigen], enabled: true);

      expect(await client.run(AiTask.splitTask, input: 'x'), 'Von dir');
      expect(standard.calls, 0);
    });

    test('fällt er aus, bekommt niemand sonst den Text', () async {
      final eigen = _Own(failWith: 'Der Server schweigt.');
      final zweiter = _Own(answer: 'Zweiter');
      final standard = _Stage('Standard', answer: 'Von uns');
      final client = LayeredAiClient(
        [standard],
        own: [eigen, zweiter],
        enabled: true,
      );

      await expectLater(
        client.run(AiTask.splitTask, input: 'x'),
        throwsA(
          isA<AiUnavailableException>().having(
            (e) => e.reason,
            'reason',
            allOf(contains('Der Server schweigt.'), contains('keinen anderen')),
          ),
        ),
      );
      expect(eigen.calls, 1);
      expect(zweiter.calls, 0);
      expect(standard.calls, 0);
    });

    test('auch nach einem unerwarteten Fehler nicht', () async {
      final standard = _Stage('Standard', answer: 'Von uns');
      final client = LayeredAiClient(
        [standard],
        own: [_Own()], // ohne Antwort: `answer!` wirft
        enabled: true,
      );

      await expectLater(
        client.run(AiTask.splitTask, input: 'x'),
        throwsA(isA<AiUnavailableException>()),
      );
      expect(standard.calls, 0);
    });

    test('auch ein abgelehnter Zugang gibt nichts weiter', () async {
      // So sieht OpenRouter nach einem 401 aus: verbunden, aber nicht nutzbar.
      final eigen = _Own(failWith: 'Bitte neu verbinden.', enabled: false);
      final standard = _Stage('Standard', answer: 'Von uns');
      final client = LayeredAiClient([standard], own: [eigen], enabled: true);

      expect(client.isEnabled, isTrue);
      await expectLater(
        client.run(AiTask.splitTask, input: 'x'),
        throwsA(isA<AiUnavailableException>()),
      );
      await expectLater(client.probe(), throwsA(isA<AiUnavailableException>()));
      expect(standard.calls, 0);
    });

    test('nicht verbunden: die mitgebrachte KI antwortet', () async {
      final eigen = _Own(answer: 'nie', isConnected: false);
      final standard = _Stage('Standard', answer: 'Von uns');
      final client = LayeredAiClient([standard], own: [eigen], enabled: true);

      expect(await client.run(AiTask.splitTask, input: 'x'), 'Von uns');
      expect(eigen.calls, 0);
    });

    test('der KI-Schalter steht auch über ihm', () async {
      final eigen = _Own(answer: 'a');
      final client = LayeredAiClient(const [], own: [eigen], enabled: true)
        ..setEnabled(enabled: false);

      expect(client.isEnabled, isFalse);
      expect(eigen.isEnabled, isFalse);
      await expectLater(
        client.run(AiTask.splitTask, input: 'x'),
        throwsA(isA<AiUnavailableException>()),
      );
      expect(eigen.calls, 0);
    });
  });

  test(
    'die oberste Stufe antwortet, die anderen bleiben unangetastet',
    () async {
      final fertig = _Stage('fertiger Zugang', answer: 'Von oben');
      final standard = _Stage('Standard', answer: 'Von unten');

      final client = LayeredAiClient([fertig, standard], enabled: true);

      expect(await client.run(AiTask.splitTask, input: 'x'), 'Von oben');
      expect(standard.calls, 0);
    },
  );

  test('fällt die obere Stufe aus, übernimmt die nächste – lautlos', () async {
    final fertig = _Stage('fertiger Zugang', failWith: 'Limit erreicht');
    final standard = _Stage('Standard', answer: 'Von unten');

    final client = LayeredAiClient([fertig, standard], enabled: true);

    expect(await client.run(AiTask.splitTask, input: 'x'), 'Von unten');
    expect(fertig.calls, 1);
    expect(standard.calls, 1);
  });

  test('eine abgeschaltete Stufe wird übersprungen, nicht versucht', () async {
    final aus = _Stage('aus', answer: 'nie', enabled: false);
    final standard = _Stage('Standard', answer: 'Von unten');

    final client = LayeredAiClient([aus, standard], enabled: true);

    await client.run(AiTask.splitTask, input: 'x');
    expect(aus.calls, 0);
  });

  test('fällt alles aus, kommt der Grund der letzten Stufe', () async {
    final fertig = _Stage('fertiger Zugang', failWith: 'Limit erreicht');
    final standard = _Stage('Standard', failWith: 'Backend antwortet nicht');

    final client = LayeredAiClient([fertig, standard], enabled: true);

    await expectLater(
      client.run(AiTask.splitTask, input: 'x'),
      throwsA(
        isA<AiUnavailableException>().having(
          (e) => e.reason,
          'reason',
          'Backend antwortet nicht',
        ),
      ),
    );
  });

  test('der KI-Schalter schaltet alle Stufen', () {
    final fertig = _Stage('fertiger Zugang', answer: 'a');
    final standard = _Stage('Standard', answer: 'b');

    final client = LayeredAiClient([fertig, standard], enabled: true)
      ..setEnabled(enabled: false);

    expect(client.isEnabled, isFalse);
    expect(fertig.isEnabled, isFalse);
    expect(standard.isEnabled, isFalse);
  });

  test('aus heißt aus – auch wenn eine Stufe könnte', () async {
    final standard = _Stage('Standard', answer: 'b');
    final client = LayeredAiClient([standard]);

    await expectLater(
      client.run(AiTask.splitTask, input: 'x'),
      throwsA(
        isA<AiUnavailableException>().having(
          (e) => e.reason,
          'reason',
          contains('Einstellungen'),
        ),
      ),
    );
    expect(standard.calls, 0);
  });

  test('an, aber nichts hinterlegt: das sagt die App ehrlich', () async {
    final client = LayeredAiClient([
      _Stage('nichts', answer: 'x', enabled: false),
    ], enabled: true);

    expect(client.isEnabled, isFalse);
    await expectLater(
      client.probe(),
      throwsA(
        isA<AiUnavailableException>().having(
          (e) => e.reason,
          'reason',
          contains('kein KI-Zugang'),
        ),
      ),
    );
  });

  test('auch ein unerwarteter Fehler fällt weich', () async {
    // Etwa ein TypeError, weil ein Server etwas anderes schickt als
    // dokumentiert. Vorher blieb der Ablauf dabei stehen.
    final broken = _Stage('kaputt'); // ohne Antwort: `answer!` wirft
    final standard = _Stage('Standard', answer: 'Von unten');

    expect(
      await LayeredAiClient([
        broken,
        standard,
      ], enabled: true).run(AiTask.splitTask, input: 'x'),
      'Von unten',
    );
    await expectLater(
      LayeredAiClient([broken], enabled: true).probe(),
      throwsA(isA<AiUnavailableException>()),
    );
  });
}
