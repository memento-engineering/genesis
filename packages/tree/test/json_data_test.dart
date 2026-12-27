import 'dart:collection';
import 'dart:convert';
import 'dart:math';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/recording_build_owner.dart';
import 'src/recording_painter.dart';

enum Colour { red, green }

/// An enum that is written as a number of its own, or as a map.
enum Level {
  low('L'),
  high({'rank': 2});

  const Level(this.json);

  final Object json;

  Object toJson() => json;
}

/// An enum whose `toJson` cannot be called as `jsonEncode` calls one.
enum Unit {
  metre;

  Object toJson(String locale) => locale;
}

/// An object whose `toJson` is [read], and which counts the calls.
class Told {
  Told(this.read);

  final Object? Function() read;
  int calls = 0;

  Object? toJson() {
    calls++;
    return read();
  }
}

class Untold {}

class NeedsArgument {
  Object? toJson(int indent) => indent;
}

/// An object whose `toJson` has a type parameter.
class Generic {
  Object? toJson<T>() => 1;
}

class Callable {
  Object? call() => 1;
}

/// An object whose `toJson` is a getter for an object with a `call` method.
class Getter {
  Callable get toJson => Callable();
}

/// An object that answers `toJson` only through [noSuchMethod].
class Answering {
  @override
  Object? noSuchMethod(Invocation invocation) => 1;
}

/// A map that is no JSON object, but has a `toJson`.
class Flags extends MapBase<int, bool> {
  Flags(this.raw);

  final Map<int, bool> raw;

  @override
  Iterable<int> get keys => raw.keys;

  @override
  bool? operator [](Object? key) => raw[key];

  @override
  void operator []=(int key, bool value) => raw[key] = value;

  @override
  bool? remove(Object? key) => raw.remove(key);

  @override
  void clear() => raw.clear();

  Object? toJson() => {
    for (final MapEntry(:key, :value) in raw.entries) '$key': value,
  };
}

/// Shows `builder()`, and builds it again after [rebuild].
class Host extends StatefulComponent {
  const Host(this.builder, this.states);

  final Component Function() builder;
  final List<HostState> states;

  @override
  State<Host> createState() => HostState();
}

class HostState extends State<Host> {
  @override
  void initState() => component.states.add(this);

  void rebuild() => setState(() {});

  @override
  Component build(BuildContext context) => component.builder();
}

/// A mounted document that shows `JsonData('v', value)`. An error that is
/// reported in its mount or in a frame leaves the call that ran it.
class Mounted {
  Mounted(this.value) {
    addTearDown(binding.dispose);
    throwReported(
      _owner,
      () => binding.attachRoot(
        Document(
          painter: RecordingPainter((context) {
            paints++;
            root = context.root;
            _out.clear();
            // ignore: invalid_use_of_protected_member
            JsonPainter(_out).paint(context);
          }),
          child: Host(() => JsonData('v', value), _states),
        ),
      ),
    );
  }

  final RecordingBuildOwner _owner = RecordingBuildOwner();
  late final TreeBinding binding = TreeBinding(owner: _owner);
  final List<HostState> _states = [];
  final StringBuffer _out = StringBuffer();
  Object? value;
  int paints = 0;

  /// The root of the last paint.
  RenderData? root;

  /// Builds a new [JsonData] for [value] and runs the frame.
  void rebuild() {
    _states.single.rebuild();
    throwReported(_owner, binding.pump);
  }

  void show(Object? value) {
    this.value = value;
    rebuild();
  }

  /// What a [JsonPainter] wrote in the last paint.
  String get text => _out.toString();
}

/// What a [JsonPainter] writes for a document that shows [component]. Throws
/// what the painter refuses it with.
String writeComponent(Component component) {
  final out = StringBuffer();
  final owner = RecordingBuildOwner();
  final binding = TreeBinding(owner: owner);
  addTearDown(binding.dispose);
  throwReported(
    owner,
    () => binding.attachRoot(
      Document(painter: JsonPainter(out), child: component),
    ),
  );
  return out.toString();
}

String write(Object? value) => writeComponent(JsonData('v', value));

Matcher refuses(Type type, String name) => throwsA(
  isA<ArgumentError>()
      .having((error) => error.name, 'name', 'value')
      .having((error) => error.invalidValue, 'invalidValue', isNull)
      .having(
        (error) => '${error.message}',
        'message',
        allOf(contains(' $type '), contains('"$name"')),
      ),
);

Matcher refusesCycle(String name) => throwsA(
  isA<ArgumentError>()
      .having((error) => error.name, 'name', 'value')
      .having((error) => error.invalidValue, 'invalidValue', isNull)
      .having(
        (error) => '${error.message}',
        'message',
        allOf(contains('contains itself'), contains('"$name"')),
      ),
);

/// The message of the [ArgumentError] that building [value] throws.
String refusalOf(Object? value) {
  try {
    write(value);
  } on ArgumentError catch (error) {
    return '${error.message}';
  }
  fail('$value was not refused');
}

/// A random value of the kinds that [JsonData] and [jsonEncode] both take.
Object? randomValue(Random random, int depth) => switch (random.nextInt(
  depth == 0 ? 6 : 9,
)) {
  0 => null,
  1 => random.nextBool(),
  2 => random.nextInt(2000) - 1000,
  3 => random.nextDouble(),
  4 => 'text "${random.nextInt(100)}"\n',
  5 => Level.low,
  6 => {
    for (var i = random.nextInt(4); i > 0; i--)
      'k${random.nextInt(9)}': randomValue(random, depth - 1),
  },
  7 => [
    for (var i = random.nextInt(4); i > 0; i--) randomValue(random, depth - 1),
  ],
  _ => () {
    final inner = {'told': randomValue(random, depth - 1)};
    return Told(() => inner);
  }(),
};

void main() {
  group('a scalar', () {
    test('is written as it is, and an enum by its name', () {
      expect(write(null), '{"v":null}');
      expect(write(true), '{"v":true}');
      expect(write(1), '{"v":1}');
      expect(write(1.5), '{"v":1.5}');
      expect(write('a'), '{"v":"a"}');
      expect(write(Colour.red), '{"v":"red"}');
    });

    test('may be NaN or an infinity, which only the painter refuses', () {
      for (final value in [double.nan, double.infinity, -double.infinity]) {
        RenderData? root;
        final binding = TreeBinding();
        addTearDown(binding.dispose);
        binding.attachRoot(
          Document(
            painter: RecordingPainter((context) => root = context.root),
            child: JsonData('v', value),
          ),
        );
        expect((root! as RenderField).value, same(value));
        expect(() => write(value), throwsStateError);
      }
    });

    test('can be given in a const component', () {
      expect(writeComponent(const JsonData('v', 1)), '{"v":1}');
    });
  });

  group('an enum that declares toJson', () {
    test('is written as what toJson returns', () {
      expect(write(Level.low), '{"v":"L"}');
      expect(write(Level.high), '{"v":{"rank":2}}');
      expect(
        write([Level.low]),
        jsonEncode({
          'v': [Level.low],
        }),
      );
    });

    test('is written by its name in a Field', () {
      expect(writeComponent(const Field('v', Level.low)), '{"v":"low"}');
      expect(writeComponent(const Field('v', Level.high)), '{"v":"high"}');
    });

    test('is written by its name when toJson needs an argument', () {
      expect(write(Unit.metre), '{"v":"metre"}');
    });

    test('is refused as the result of another toJson', () {
      expect(() => write(Told(() => Level.low)), refuses(Level, 'v'));
      expect(write(Told(() => Colour.green)), '{"v":"green"}');
    });
  });

  group('a structure', () {
    test('is written as jsonEncode writes it', () {
      final value = {
        'name': 'alpha',
        'none': null,
        'empty map': <String, Object?>{},
        'empty list': <Object?>[],
        'list': [
          1,
          [2.5, null],
          {
            'deep': [true, <Object?>[], <String, int>{}],
          },
        ],
        'map': {
          'inner': {'x': -1},
        },
      };

      expect(write(value), jsonEncode({'v': value}));
      expect(write(<int, int>{}), '{"v":{}}');
    });

    test('is written as jsonEncode writes it, for random values', () {
      for (var seed = 0; seed < 300; seed++) {
        final value = randomValue(Random(seed), 4);
        expect(write(value), jsonEncode({'v': value}), reason: 'seed $seed');
      }
    });

    test('mounts one element of its own for a whole value', () {
      final value = {
        'a': [
          1,
          {'b': null},
        ],
        'c': 'x',
      };
      final mounted = Mounted(value);
      var count = 0;
      void visit(Element element) {
        if (element.component is JsonData) count++;
        element.visitChildren(visit);
      }

      visit(mounted.binding.rootElement!);

      expect(count, 1);
      expect(mounted.text, jsonEncode({'v': value}));
    });

    test('builds a node, a sequence of items and fields', () {
      final root =
          Mounted({
                'list': [1, <String, int>{}, <int>[]],
                'one': 1,
              }).root!
              as RenderNode;

      expect(root.children.map((child) => child.name), ['list', 'one']);
      final list = root.children.first as RenderSequence;
      expect(list.children, [
        isA<RenderField>(),
        isA<RenderNode>(),
        isA<RenderSequence>(),
      ]);
      expect(list.children.map((child) => child.name), everyElement('item'));
      expect(root.children.last, isA<RenderField>());
    });

    test('may be a Map<dynamic, dynamic> whose keys are strings', () {
      expect(write(<dynamic, dynamic>{'a': 1, 'b': 2}), '{"v":{"a":1,"b":2}}');
    });

    test('keeps a key given to JsonData on JsonData alone', () {
      final key = GlobalKey();
      final binding = TreeBinding();
      addTearDown(binding.dispose);
      binding.attachRoot(
        Document(
          painter: JsonPainter(StringBuffer()),
          child: JsonData('v', 1, key: key),
        ),
      );

      final below = <Key?>[];
      void visit(Element element) {
        if (element.component is JsonData) {
          expect(element.component.key, same(key));
          element.visitChildren((child) => below.add(child.component.key));
        }
        element.visitChildren(visit);
      }

      visit(binding.rootElement!);

      expect(below, [isNull]);
    });

    test('gives no element the key of a wire id', () {
      final keys = <Key>[];
      void visit(Element element) {
        final key = element.component.key;
        if (key != null) keys.add(key);
        element.visitChildren(visit);
      }

      visit(Mounted({'id': 1}).binding.rootElement!);

      expect(keys, isNotEmpty);
      expect(keys, isNot(contains(const ValueKey('id'))));
    });
  });

  group('toJson', () {
    test('is shown at the top, in a map and in a list', () {
      Told told() => Told(() => {'a': 1});

      expect(write(told()), '{"v":{"a":1}}');
      expect(write({'x': told()}), '{"v":{"x":{"a":1}}}');
      expect(write([told()]), '{"v":[{"a":1}]}');
      expect(write(Told(() => null)), '{"v":null}');
    });

    test('is called for an object inside what a toJson returned', () {
      final inner = Told(() => 'in');

      expect(write(Told(() => {'x': inner})), '{"v":{"x":"in"}}');
      expect(inner.calls, 1);
      expect(write(Told(() => [inner])), '{"v":["in"]}');
      expect(inner.calls, 2);
    });

    test('is asked of a map that is not shown as one', () {
      final Map<int, bool> flags = Flags({1: true});

      expect(write(flags), '{"v":{"1":true}}');
      expect(write(flags), jsonEncode({'v': flags}));
    });

    test('is called once in each build', () {
      var count = 0;
      final told = Told(() => {'count': ++count});
      final mounted = Mounted(told);
      expect(told.calls, 1);
      expect(mounted.text, '{"v":{"count":1}}');

      mounted.rebuild();

      expect(told.calls, 2);
      expect(mounted.text, '{"v":{"count":2}}');

      final nested = Told(() => 'in');
      final deep = Mounted({
        'a': [nested],
      });
      expect(nested.calls, 1);

      deep.rebuild();

      expect(nested.calls, 2);
      expect(deep.text, '{"v":{"a":["in"]}}');
    });

    test('may change the map or list it stands in, which is read before', () {
      final grown = <Object?>[];
      grown.add(
        Told(() {
          grown.add(2);
          return 1;
        }),
      );
      expect(write(grown), '{"v":[1]}');

      final shrunk = <Object?>[];
      shrunk.addAll([Told(() => (shrunk..removeLast()).length), 2]);
      expect(write(shrunk), '{"v":[1,2]}');

      final added = <String, Object?>{};
      added['a'] = Told(() => added['b'] = 2);
      expect(write(added), '{"v":{"a":2}}');

      final removed = <String, Object?>{};
      removed['a'] = Told(() => removed.remove('b'));
      removed['b'] = 2;
      expect(write(removed), '{"v":{"a":2,"b":2}}');

      final changed = <String, Object?>{};
      changed['a'] = Told(() => changed['b'] = 9);
      changed['b'] = 2;
      expect(write(changed), '{"v":{"a":9,"b":2}}');

      final changedList = <Object?>[];
      changedList.addAll([Told(() => changedList[1] = 9), 2]);
      expect(write(changedList), '{"v":[9,2]}');
    });

    test('that throws is not taken for a missing one', () {
      const format = FormatException('no');
      expect(() => write(Told(() => throw format)), throwsA(same(format)));

      Object? thrown;
      final told = Told(() {
        try {
          return (1 as dynamic).missing as Object?;
        } on NoSuchMethodError catch (error) {
          thrown = error;
          rethrow;
        }
      });
      expect(
        () => write(told),
        throwsA(predicate((error) => identical(error, thrown))),
      );
      expect(thrown, isA<NoSuchMethodError>());
    });
  });

  group('an unsupported value', () {
    test('is refused by its type and its name', () {
      for (final value in <Object>[
        {1},
        DateTime(2026),
        Duration.zero,
        [1].map((item) => item),
        {1: 'a'},
        Untold(),
        NeedsArgument(),
      ]) {
        expect(() => write(value), refuses(value.runtimeType, 'v'));
      }
    });

    test('may be one whose toJson only jsonEncode can call', () {
      for (final value in [Generic(), Getter(), Answering()]) {
        expect(jsonEncode({'v': value}), '{"v":1}');
        expect(() => write(value), refuses(value.runtimeType, 'v'));
      }
    });

    test('is refused as the result of a toJson, by the type returned', () {
      expect(() => write(Told(() => Told(() => 1))), refuses(Told, 'v'));
      expect(() => write(Told(() => DateTime(2026))), refuses(DateTime, 'v'));
      expect(() => write(Told(Untold.new)), refuses(Untold, 'v'));
    });

    test('is named by the entry it stands under, or item in a list', () {
      expect(
        () => write({
          'outer': {'inner': Untold()},
        }),
        refuses(Untold, 'inner'),
      );
      expect(
        () => write({
          'outer': [Untold()],
        }),
        refuses(Untold, 'item'),
      );

      String message(String name) =>
          'JsonData cannot show the Untold given for "$name". It shows null, '
          'a bool, a number, a string, an enum, a map whose keys are all '
          'strings, a list, and an object whose toJson takes no argument and '
          'returns one of these.';
      expect(refusalOf(Untold()), message('v'));
      expect(refusalOf({'inner': Untold()}), message('inner'));
      expect(refusalOf([Untold()]), message('item'));
      expect(refusalOf({'told': Told(Untold.new)}), message('told'));
    });
  });

  group('a value that contains itself', () {
    test('is refused', () {
      final list = <Object?>[];
      list.add(list);
      expect(() => write(list), refusesCycle('item'));

      final map = <String, Object?>{};
      map['a'] = {
        'b': {'c': map},
      };
      expect(() => write(map), refusesCycle('c'));

      late final Told told;
      told = Told(() => {'self': told});
      expect(() => write(told), refusesCycle('self'));
      expect(told.calls, 1);
    });

    test('is refused two levels down, by the name it stands under', () {
      final inList = <Object?>[];
      inList.add({'again': inList});
      expect(
        refusalOf(inList),
        'The ${inList.runtimeType} given for "again" contains itself, so it '
        'has no end and cannot be shown.',
      );

      final inMap = <String, Object?>{};
      inMap['list'] = [inMap];
      expect(
        refusalOf(inMap),
        'The ${inMap.runtimeType} given for "item" contains itself, so it '
        'has no end and cannot be shown.',
      );
    });

    test('is reported when an update brings it, and shows as an error '
        'node', () {
      final mounted = Mounted({'a': 1});
      expect(mounted.paints, 1);
      final list = <Object?>[];
      list.add(list);

      // The one report of the frame.
      expect(() => mounted.show(list), refusesCycle('item'));
      expect(mounted.paints, 2);
      expect(
        mounted.text,
        allOf(
          startsWith('{"error-1":{"message":"Invalid argument'),
          contains('contains itself'),
          matches(r'"context":"building JsonData#\d+"\}\}$'),
        ),
      );

      mounted.show({'a': 2});
      expect(mounted.paints, 3);
      expect(mounted.text, '{"v":{"a":2}}');
    });

    test('is not one value at two places', () {
      final list = [1];

      expect(write({'a': list, 'b': list}), '{"v":{"a":[1],"b":[1]}}');
      expect(
        write({
          'a': [list],
          'b': {'c': list},
        }),
        '{"v":{"a":[[1]],"b":{"c":[1]}}}',
      );
    });
  });

  group('an update', () {
    test('keeps the render object of each entry in another order', () {
      final mounted = Mounted({
        'a': 1,
        'b': {'x': 2},
        'c': 3,
      });
      final before = {
        for (final child in mounted.root!.children.cast<RenderData>())
          child.name: child,
      };

      mounted.show({
        'c': 3,
        'a': 1,
        'b': {'x': 2},
      });

      expect(mounted.text, '{"v":{"c":3,"a":1,"b":{"x":2}}}');
      final after = mounted.root!.children.cast<RenderData>();
      expect(after, hasLength(3));
      for (final child in after) {
        expect(child, same(before[child.name]));
      }

      final nested = Mounted({
        'a': 1,
        'b': {'x': 2},
      });
      RenderData child(RenderData parent, String name) => parent.children
          .cast<RenderData>()
          .singleWhere((child) => child.name == name);
      final a = child(nested.root!, 'a');
      final b = child(nested.root!, 'b');
      final x = child(b, 'x');

      nested.show({
        'b': {'x': 2},
        'a': 1,
      });

      expect(nested.text, '{"v":{"b":{"x":2},"a":1}}');
      expect(child(nested.root!, 'a'), same(a));
      expect(child(nested.root!, 'b'), same(b));
      expect(child(b, 'x'), same(x));
    });

    test('keeps the render object of each entry, whatever its kind', () {
      final kinds = <String, (Object?, Object?)>{
        'maps': ({'x': 1}, {'x': 2}),
        'lists': ([1], [2]),
        'enums': (Colour.red, Colour.green),
        'objects shown as a scalar': (Told(() => 1), Told(() => 2)),
        'objects shown as a map': (Told(() => {'x': 1}), Told(() => {'x': 2})),
      };
      for (final MapEntry(key: kind, value: (a, b)) in kinds.entries) {
        final mounted = Mounted({'a': a, 'b': b});
        final before = mounted.root!.children.cast<RenderData>().toList();

        mounted.show({'b': b, 'a': a});

        final after = mounted.root!.children.cast<RenderData>();
        expect(after.map((child) => child.name), ['b', 'a'], reason: kind);
        expect(after.first, same(before.last), reason: kind);
        expect(after.last, same(before.first), reason: kind);
      }
    });

    test('matches the items of a list by position', () {
      final mounted = Mounted(['a', 'b']);
      final before = List.of(mounted.root!.children);

      mounted.show(['new', 'a', 'b']);

      expect(mounted.text, '{"v":["new","a","b"]}');
      final after = mounted.root!.children;
      expect(after[0], same(before[0]));
      expect(after[1], same(before[1]));
      expect((before[0] as RenderField).value, 'new');
      expect((before[1] as RenderField).value, 'a');
    });

    test('may change the kind of the value', () {
      final mounted = Mounted({'x': 1});

      mounted.show({
        'x': {'a': 1},
      });
      expect(mounted.text, '{"v":{"x":{"a":1}}}');
      mounted.show({
        'x': [1, 2],
      });
      expect(mounted.text, '{"v":{"x":[1,2]}}');
      mounted.show({'x': 'end'});
      expect(mounted.text, '{"v":{"x":"end"}}');

      mounted.show([1]);
      expect(mounted.text, '{"v":[1]}');
      mounted.show(2);
      expect(mounted.text, '{"v":2}');
    });

    test('reads a map again that was changed in place', () {
      final map = <String, Object?>{'a': 1, 'b': 2};
      final mounted = Mounted(map);

      map
        ..remove('a')
        ..['b'] = 3
        ..['c'] = 4;
      mounted.rebuild();

      expect(mounted.text, '{"v":{"b":3,"c":4}}');
    });
  });
}
