import "package:test/test.dart";

void main() {
  test("copying const filter maps allows pagination param updates", () {
    expect(() {
      final Map<String, String> params = const <String, String>{};
      params["ordering"] = "name";
    }, throwsA(isA<UnsupportedError>()));

    final Map<String, String> params = Map<String, String>.from(
      const <String, String>{},
    );
    params["ordering"] = "name";
    params["search"] = "SYN-BIN-A";

    expect(params["ordering"], "name");
    expect(params["search"], "SYN-BIN-A");
  });
}
