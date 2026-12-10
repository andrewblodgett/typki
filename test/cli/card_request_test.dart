import 'package:flutter_test/flutter_test.dart';
import 'package:typki/cli/card_request.dart';

void main() {
  test('one card or a list of cards is read', () {
    final single = parseCardRequests('{"front": "a", "back": "b", "deck": "D"}');
    expect(single.single.front, 'a');
    expect(single.single.deck, 'D');
    final list = parseCardRequests('[{"front": "a", "back": "b"}, {"front": "c", "back": "d"}]');
    expect(list.map((card) => card.front), ['a', 'c']);
  });

  test('tags may be a list or a string, and repeats are dropped', () {
    final fromList = parseCardRequests('{"front": "a", "back": "b", "tags": ["x", "y", "x"]}');
    expect(fromList.single.tags, ['x', 'y']);
    final fromString = parseCardRequests('{"front": "a", "back": "b", "tags": "x  y"}');
    expect(fromString.single.tags, ['x', 'y']);
  });

  test('mistakes are reported with the card they are in', () {
    void expectProblem(String json, String message) => expect(
      () => parseCardRequests(json),
      throwsA(
        isA<FormatException>().having((error) => error.message, 'message', contains(message)),
      ),
    );
    expectProblem('{"front": "a"', 'not valid JSON');
    expectProblem('[]', 'no cards');
    expectProblem('[{"front": "a", "back": "b"}, 3]', 'Card 2 is not a JSON object');
    expectProblem('{"front": "a"}', 'needs "back" as a string');
    expectProblem('{"front": "a", "back": "b", "deck_name": "D"}', 'unknown keys deck_name');
    expectProblem('{"front": "a", "back": "b", "tags": [1]}', '"tags" as a list of strings');
  });
}
