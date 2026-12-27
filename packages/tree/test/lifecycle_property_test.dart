// Drives a small declared tree through random steps and checks, after each
// one, that the element tree is what the model declares.
//
// The model is a set of hosts, each showing a component. Three of them always
// stand under the root; two more are placed by the components themselves, so
// they may be nested, moved, dropped or mounted again. Three GlobalKeys move
// between the hosts. Every choice comes from the seed, so a failure is
// replayed by running its seed alone.
import 'dart:math';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/src/element.dart'
    show buildFailedAtOrAbove, parentOf;
import 'package:test/test.dart';

import 'src/fixtures.dart';
import 'src/recording_build_owner.dart';

/// Seeds run by each test.
const _seedCount = 4000;

/// The steps one seed takes at most.
const _maxSteps = 8;

/// The flushes a driver may need before nothing is owed, when a disposal
/// throws. Otherwise one is enough.
const _maxFlushes = 8;

/// Hosts below this index always stand under the root. The others are placed
/// by the components that a host shows.
const _topCount = 3;
const _hostCount = 5;

/// How a run is driven.
enum LifecycleMode { flushes, throws, directUpdates }

enum _Fault { build, dispose, deactivate }

class _Injected implements Exception {
  _Injected(this.fault);
  final _Fault fault;
  @override
  String toString() => 'injected ${fault.name}';
}

/// Records the life of its state, and throws where the run armed a throw.
abstract class _TrackedState<T extends StatefulComponent> extends State<T> {
  void refresh() => setState(() {});

  LifecycleRun get run;

  @override
  void initState() {
    run._initCounts.update(this, (n) => n + 1, ifAbsent: () => 1);
  }

  @override
  void deactivate() => run._reach(_Fault.deactivate, this);

  @override
  void dispose() {
    run._disposeCounts.update(this, (n) => n + 1, ifAbsent: () => 1);
    run._reach(_Fault.dispose, this);
  }
}

/// A stateful component, with or without a child, that may carry a key.
class _Cell extends StatefulComponent {
  const _Cell(this.run, {this.child, super.key});
  final LifecycleRun run;
  final Component? child;
  @override
  State<_Cell> createState() => _CellState();
}

class _CellState extends _TrackedState<_Cell> {
  @override
  LifecycleRun get run => component.run;
  @override
  Component build(BuildContext context) {
    run._reach(_Fault.build, this);
    return component.child ?? const Leaf('cell');
  }
}

/// Shows what the model declares for the host at [index].
class _ModelHost extends StatefulComponent {
  const _ModelHost(this.run, this.index);
  final LifecycleRun run;
  final int index;
  @override
  State<_ModelHost> createState() => _ModelHostState();
}

class _ModelHostState extends _TrackedState<_ModelHost> {
  @override
  LifecycleRun get run => component.run;
  @override
  Component build(BuildContext context) {
    run._reach(_Fault.build, this);
    return run.shown[component.index];
  }
}

bool _isDuplicateKeyError(Object error) =>
    error is StateError && error.message.contains('Duplicate GlobalKey');

/// One run: the model, the tree built from it, and the checks between them.
class LifecycleRun {
  /// Takes every choice from [random]; [name] is named by a failure.
  LifecycleRun(this.random, this.mode, this.name);

  final Random random;
  final LifecycleMode mode;
  final String name;

  final RecordingBuildOwner owner = RecordingBuildOwner();
  late final Element root;
  late Node rootComponent;

  final List<GlobalKey> keys = [
    for (var i = 0; i < 3; i++) GlobalKey(debugLabel: 'k$i'),
  ];

  /// What each host shows: the model.
  final List<Component> shown = List.filled(_hostCount, const Leaf('empty'));

  /// Whether a top host is a [Node] in the root component, which only a
  /// direct update of the root changes.
  final List<bool> inline = List.filled(_topCount, false);
  final List<Component> _tops = [];

  /// Components made earlier, to show the same instance again.
  final List<Component> _made = [];

  final Map<_TrackedState, int> _initCounts = Map.identity();
  final Map<_TrackedState, int> _disposeCounts = Map.identity();

  _Fault? _armed;
  int _reachesLeft = 0;
  bool _fired = false;

  int _step = 0;

  final List<String Function()> _history = [];

  // The step in which each key came to be at two places, while it is.
  final Map<GlobalKey, int> _duplicateSince = {};
  int _lastDuplicateError = -1;

  bool _chance(int oneIn) => random.nextInt(oneIn) == oneIn - 1;
  T _pick<T>(List<T> from) => from[random.nextInt(from.length)];

  /// Called wherever a [fault] may be injected; throws when it is armed.
  void _reach(_Fault fault, _TrackedState state) {
    if (_armed != fault || _reachesLeft-- > 0) return;
    _armed = null;
    _fired = true;
    throw _Injected(fault);
  }

  Never _fail(String what) => fail(
    '$what\n  in $name (${mode.name}), step $_step\n'
    '${_history.map((entry) => entry()).join('\n')}',
  );

  // --- The model -------------------------------------------------------------

  static List<Component> _childrenOf(Component component) =>
      switch (component) {
        Node(:final children) => children,
        _Cell(:final child?) => [child],
        _ => const [],
      };

  static int _highestHost(Component component) => [
    if (component is _ModelHost) component.index,
    ..._childrenOf(component).map(_highestHost),
  ].fold(-1, max);

  Component _remember(Component component) {
    _made.add(component);
    if (_made.length > 12) _made.removeAt(0);
    return component;
  }

  /// A new component that places only hosts below [hostLimit].
  Component _generate(int depth, int hostLimit) {
    switch (random.nextInt(depth == 0 ? 3 : 9)) {
      case 1:
        return _Cell(this);
      case 2:
        return _remember(_Cell(this, key: _pick(keys)));
      case 3 || 4:
        return _remember(
          Node(
            'n',
            key: _chance(2) ? ValueKey(random.nextInt(3)) : null,
            children: _generateChildren(depth - 1, hostLimit),
          ),
        );
      case 5:
        final key = _pick(keys);
        final child = _generate(depth - 1, hostLimit);
        return _remember(_Cell(this, key: key, child: child));
      case 6:
        final key = _pick(keys);
        final children = _generateChildren(depth - 1, hostLimit);
        return _remember(Node('n', key: key, children: children));
      case 7 when hostLimit > _topCount:
        return _ModelHost(
          this,
          _topCount + random.nextInt(hostLimit - _topCount),
        );
      case 8 when _made.isNotEmpty:
        final made = _pick(_made);
        if (_highestHost(made) < hostLimit) return made;
    }
    // Not const: the same shape is a different instance each time.
    // ignore: prefer_const_constructors
    return Leaf('x');
  }

  List<Component> _generateChildren(int depth, int hostLimit) => _distinct([
    for (var n = random.nextInt(4); n > 0; n--) _generate(depth, hostLimit),
  ]);

  /// [components] without those whose key an earlier one carries.
  static List<Component> _distinct(List<Component> components) {
    final seen = <Key>{};
    return [
      for (final component in components)
        if (component.key case final key?)
          if (seen.add(key)) component else ...const []
        else
          component,
    ];
  }

  Component _withChildren(Component component, List<Component> children) =>
      switch (component) {
        Node(:final name, :final key) => Node(
          name,
          key: key,
          children: children,
        ),
        _Cell(:final key) => _Cell(this, key: key, child: children.firstOrNull),
        _ => component,
      };

  /// [component] rebuilt with [change] applied to every component beneath it
  /// and then to itself. What [change] leaves alone stays the same instance.
  Component? _rewrite(
    Component component,
    Component? Function(Component component) change,
  ) {
    final before = _childrenOf(component);
    final after = [for (final child in before) ?_rewrite(child, change)];
    var same = before.length == after.length;
    for (var i = 0; same && i < after.length; i++) {
      same = identical(before[i], after[i]);
    }
    return change(same ? component : _withChildren(component, after));
  }

  /// Calls [visit] for every component the model declares, those shown by the
  /// hosts it places included.
  void _visitModel(void Function(Component component) visit) {
    void walk(Component component) {
      visit(component);
      _childrenOf(component).forEach(walk);
      if (component is _ModelHost) walk(shown[component.index]);
    }

    shown.take(_topCount).forEach(walk);
  }

  /// Takes out of the model every key and every host it meets again, looking
  /// at the top hosts in the order [order].
  void _removeDuplicates(List<int> order) {
    final keysSeen = <Key>{};
    final hostsSeen = <int>{};
    Component? settle(Component component) {
      final key = component.key;
      if (key is GlobalKey && !keysSeen.add(key)) return null;
      if (component is _ModelHost) {
        final index = component.index;
        if (!hostsSeen.add(index)) return null;
        shown[index] = settle(shown[index]) ?? const Leaf('empty');
        return component;
      }
      final before = _childrenOf(component);
      final after = [for (final child in before) ?settle(child)];
      return before.length == after.length &&
              Iterable<int>.generate(
                after.length,
              ).every((i) => identical(before[i], after[i]))
          ? component
          : _withChildren(component, after);
    }

    for (final index in order) {
      shown[index] = settle(shown[index]) ?? const Leaf('empty');
    }
  }

  void _mutate(int host) {
    final hostLimit = host < _topCount ? _hostCount : host;
    final content = shown[host];
    switch (random.nextInt(6)) {
      case 1:
        shown[host] = _generate(3, hostLimit);
      case 2:
        // Move a keyed component here, as the instance shown elsewhere or as
        // a new one.
        final key = _pick(keys);
        Component? moved;
        _visitModel((component) {
          if (component.key == key) moved ??= component;
        });
        var arriving = moved;
        if (arriving == null || _highestHost(arriving) >= hostLimit) {
          arriving = _Cell(this, key: key);
        } else if (_chance(2)) {
          arriving = _withChildren(arriving, _childrenOf(arriving));
        }
        final rest = _rewrite(content, (c) => c.key == key ? null : c);
        shown[host] = _chance(3)
            ? arriving
            : rest is Node
            ? _withChildren(
                rest,
                _chance(2)
                    ? [arriving, ...rest.children]
                    : [...rest.children, arriving],
              )
            : Node('n', children: _distinct([?rest, arriving]));
      case 3:
        final key = _pick(keys);
        shown[host] =
            _rewrite(content, (c) => c.key == key ? null : c) ??
            const Leaf('empty');
      case 4:
        // Another type under the same key.
        final key = _pick(keys);
        shown[host] = _rewrite(
          content,
          (c) => c.key != key
              ? c
              : c is Node
              ? _Cell(this, key: key, child: c.children.firstOrNull)
              : Node('n', key: key, children: _childrenOf(c)),
        )!;
      case 5:
        // The same shape, every instance new.
        shown[host] = _rewrite(content, (c) {
          if (c is _ModelHost) return _ModelHost(this, c.index);
          return _withChildren(c, _childrenOf(c));
        })!;
    }
  }

  /// The keys the model declares at two places.
  ///
  /// With [certain], a place beneath a component whose own key is at two
  /// places does not count: that key names one element, so what one of its
  /// places declares is never built.
  Set<GlobalKey> _keysAtTwoPlaces({bool certain = false}) {
    final uncounted = certain ? _keysAtTwoPlaces() : const <GlobalKey>{};
    final seen = <GlobalKey>{};
    final twice = <GlobalKey>{};
    void walk(Component component) {
      final key = component.key;
      if (key is GlobalKey && !seen.add(key)) twice.add(key);
      if (uncounted.contains(key)) return;
      _childrenOf(component).forEach(walk);
      if (component is _ModelHost) walk(shown[component.index]);
    }

    shown.take(_topCount).forEach(walk);
    return twice;
  }

  /// The component that stands under the root for the top host [index].
  Component _top(int index) {
    if (inline[index]) {
      return Node('top$index', key: ValueKey(index), children: [shown[index]]);
    }
    // One host stands deeper than the others, so that it builds after them.
    return index == 1
        ? Node(
            'deep',
            key: ValueKey(index),
            children: [
              Node('deeper', children: [_ModelHost(this, index)]),
            ],
          )
        : Node(
            'top$index',
            key: ValueKey(index),
            children: [_ModelHost(this, index)],
          );
  }

  String _describe(Component component, List<Component> shown) {
    String all(Iterable<Component> components) =>
        components.map((c) => _describe(c, shown)).join(', ');
    final key = component.key;
    final index = key is GlobalKey ? keys.indexOf(key) : -1;
    final label = switch (key) {
      null => '',
      GlobalKey() => '#k$index',
      ValueKey<int>(:final value) => '#$value',
      _ => '#?',
    };
    final id = identityHashCode(component).toRadixString(16);
    return switch (component) {
      Node(:final name, :final children) => '$name$label@$id[${all(children)}]',
      _Cell(:final child) =>
        'Cell$label@$id(${child == null ? '' : all([child])})',
      _ModelHost(:final index) => 'Host$index{${all([shown[index]])}}',
      _ => 'Leaf@$id',
    };
  }

  // --- The tree --------------------------------------------------------------

  /// Whether [element] has the stand-in for a failed build as its child.
  static bool _holdsStandIn(Element element) {
    var found = false;
    element.visitChildren((child) {
      found = found || child.component is ErrorComponent;
    });
    return found;
  }

  /// The elements to build again after a failure: each that has a stand-in,
  /// and each whose reconcile did not finish because nothing held the error.
  List<Element> _failed() => elementsWhere(
    root,
    (element) => _holdsStandIn(element) || buildFailedAtOrAbove(element),
  );

  Iterable<_TrackedState> get _liveStates =>
      _initCounts.keys.where((state) => !_disposeCounts.containsKey(state));

  Map<Key, State> _keyedCells() => {
    for (final state in _liveStates.whereType<_CellState>())
      if (state.component.key case final GlobalKey key) key: state,
  };

  void _checkStructure() {
    final visited = Set<Element>.identity();
    void walk(Element element, Element? parent) {
      if (!visited.add(element)) {
        _fail('element ${element.elementId} is visited by two parents');
      }
      if (!identical(parentOf(element), parent)) {
        _fail(
          'element ${element.elementId} has another parent than the one '
          'that visits it',
        );
      }
      if (!element.active) {
        _fail('element ${element.elementId} is reachable and not active');
      }
      if (element.depth != (parent?.depth ?? -1) + 1) {
        _fail('element ${element.elementId} has the wrong depth');
      }
      if (element.dirty) {
        _fail('element ${element.elementId} is dirty and no flush is owed');
      }
      element.visitChildren((child) => walk(child, element));
    }

    walk(root, null);

    final reachable = Set<BuildContext>.identity()
      ..addAll(visited.whereType<StatefulElement>().map((e) => e.context));
    final live = _liveStates.toList();
    if (live.length != reachable.length ||
        !live.every((state) => reachable.contains(state.context))) {
      _fail('the states not disposed are not the states in the tree');
    }
  }

  void _checkStateCounts() {
    if (_initCounts.values.any((n) => n != 1)) {
      _fail('a state was initialised twice');
    }
    if (_disposeCounts.values.any((n) => n != 1)) {
      _fail('a state was disposed twice');
    }
  }

  /// Compares the tree with the model, but for what a stand-in replaces.
  void _checkMatchesModel() {
    void match(Element element, Component component) {
      if (!identical(element.component, component)) {
        _fail(
          'element ${element.elementId} holds '
          '${_describe(element.component, shown)} and the model declares '
          '${_describe(component, shown)}',
        );
      }
      final declared = switch (component) {
        _ModelHost(:final index) => [shown[index]],
        _Cell(child: null) => const [Leaf('cell')],
        _ => _childrenOf(component),
      };
      final children = <Element>[];
      element.visitChildren(children.add);
      final holds = component is _ModelHost || component is _Cell;
      if (holds && children.length == 1 && _holdsStandIn(element)) return;
      if (children.length != declared.length) {
        _fail(
          'element ${element.elementId} has ${children.length} children and '
          'the model declares ${declared.length}: '
          '${_describe(component, shown)}',
        );
      }
      for (var i = 0; i < children.length; i++) {
        match(children[i], declared[i]);
      }
    }

    match(root, rootComponent);
  }

  // --- Steps -----------------------------------------------------------------

  /// Whether an error with this [context] was caught where it was built, by an
  /// element that holds or by the flush.
  static bool _isOfBuild(String? context) =>
      context == 'while rebuilding dirty elements' ||
      context != null && context.startsWith('building ');

  /// Takes the errors reported since the last call. Those that may be reported
  /// are an injected fault, where that kind is caught, and a key at two
  /// places. When the root was [takenDown], only faults of that remain.
  List<Object> _takeReported({bool takenDown = false}) => [
    for (final report in owner.takeErrors())
      switch ((report.exception, report.context)) {
        (_Injected(fault: _Fault.dispose), 'finalizing the tree') =>
          report.exception,
        (_Injected(fault: _Fault.deactivate), 'taking the tree down')
            when takenDown =>
          report.exception,
        (_Injected(fault: _Fault.build || _Fault.deactivate), final context)
            when !takenDown && _isOfBuild(context) =>
          report.exception,
        (final error, final context)
            when !takenDown &&
                _isDuplicateKeyError(error) &&
                (context == 'finalizing the tree' || _isOfBuild(context)) =>
          error,
        _ => _fail('an unexpected report: $report'),
      },
  ];

  /// Runs [work] and then flushes until nothing is owed, or [_maxFlushes]
  /// times, as a driver that catches errors does. Only the work may throw, and
  /// after a flush in which no disposal threw nothing may be owed. Returns the
  /// errors, those that were reported included.
  List<Object> _drive(List<void Function()> work) {
    final errors = <Object>[];
    void attempt(void Function() call) {
      try {
        call();
      } catch (error) {
        errors.add(error);
        if (error is! _Injected && !_isDuplicateKeyError(error)) {
          _fail('an unexpected error: $error');
        }
      }
      errors.addAll(_takeReported());
    }

    work.forEach(attempt);
    var flushes = 0;
    do {
      final before = errors.length;
      try {
        owner.flush();
      } catch (error) {
        _fail('a flush threw: $error');
      }
      final reported = _takeReported();
      errors.addAll(reported);
      flushes++;
      final disposalThrew = reported.any(
        (error) => error is _Injected && error.fault == _Fault.dispose,
      );
      if (owner.needsFlush && !disposalThrew) {
        _fail(
          'a flush left one owed, in which no disposal threw: '
          '${errors.sublist(before)}',
        );
      }
    } while (owner.needsFlush && flushes < _maxFlushes);
    return errors;
  }

  void _record(String what) {
    final step = _step;
    final snapshot = List.of(shown);
    _history.add(() {
      final tops = [
        for (var i = 0; i < _topCount; i++)
          '      ${inline[i] ? 'inline' : 'host'}$i: '
              '${_describe(snapshot[i], snapshot)}',
      ];
      return '  $step: $what\n${tops.join('\n')}';
    });
  }

  void _mount() {
    if (mode == LifecycleMode.directUpdates) {
      for (var i = 0; i < _topCount; i++) {
        inline[i] = random.nextInt(2) == 0;
      }
    }
    for (var i = _hostCount - 1; i >= 0; i--) {
      shown[i] = _generate(2, i < _topCount ? _hostCount : i);
    }
    _removeDuplicates([0, 1, 2]);
    for (var i = 0; i < _topCount; i++) {
      _tops.add(_top(i));
    }
    rootComponent = Node('root', children: List.of(_tops));
    _record('mount');
    root = owner.mountRoot(rootComponent);
    if (owner.needsFlush) _fail('a mount without moves owes a flush');
    _checkStructure();
    _checkMatchesModel();
  }

  void _takeStep() {
    final wasFailed = _failed();
    final statesBefore = wasFailed.isEmpty && _duplicateSince.isEmpty
        ? _keyedCells()
        : const <Key, State>{};
    final hadDuplicates = _duplicateSince.isNotEmpty;
    final before = List.of(shown);

    // The element that has the stand-in is marked, and builds again.
    final repairs = wasFailed.isNotEmpty && !_chance(4);

    // The model changes.
    final mutated = <int>{};
    for (var n = 1 + random.nextInt(3); n > 0; n--) {
      final host = random.nextInt(_hostCount);
      mutated.add(host);
      _mutate(host);
    }
    if (!_chance(3)) {
      final first = random.nextInt(_topCount);
      _removeDuplicates([
        ...mutated.where((i) => i < _topCount),
        for (var i = 0; i < _topCount; i++)
          if (!mutated.contains((first + i) % _topCount))
            (first + i) % _topCount,
      ]);
    }
    final marked = {
      ...mutated,
      for (var i = 0; i < _hostCount; i++)
        if (!identical(before[i], shown[i])) i,
    };
    final updatesRoot =
        mode == LifecycleMode.directUpdates &&
        (marked.any((i) => i < _topCount && inline[i]) || _chance(3));
    if (updatesRoot) {
      final all = _chance(4);
      for (var i = 0; i < _topCount; i++) {
        if (all || inline[i] && marked.contains(i)) _tops[i] = _top(i);
      }
      rootComponent = Node('root', children: List.of(_tops));
    }

    _fired = false;
    _armed = null;
    _Fault? fault;
    if (mode != LifecycleMode.flushes &&
        _chance(mode == LifecycleMode.throws ? 2 : 3)) {
      fault = _pick(_Fault.values);
      _armed = fault;
      _reachesLeft = random.nextInt(fault == _Fault.build ? 8 : 4);
    }

    final throws = fault == null
        ? ''
        : ', ${fault.name} throws after $_reachesLeft';
    final repair = switch ((wasFailed.isNotEmpty, repairs)) {
      (false, _) => '',
      (_, false) => ', not repaired',
      _ => ', repaired',
    };
    _record('${updatesRoot ? 'update and ' : ''}mark $marked$throws$repair');
    final errors = _drive([
      if (repairs)
        for (final element in wasFailed) element.markNeedsRebuild,
      for (final state in _liveStates.whereType<_ModelHostState>().toList())
        if (marked.contains(state.component.index)) state.refresh,
      if (updatesRoot) ...[
        () => root.update(rootComponent),
        owner.finalizeTree,
      ],
    ]);
    _armed = null;
    if (owner.needsFlush) {
      _fail('a flush is still owed after $_maxFlushes flushes: $errors');
    }
    if (errors.isNotEmpty) _history.add(() => '      errors $errors');
    if (errors.any(_isDuplicateKeyError)) _lastDuplicateError = _step;

    _checkStructure();
    _checkStateCounts();

    final failed = _failed();
    // A reconcile that did not finish, because nothing held its error, may
    // still have a place that the model gave up.
    final unfinished = elementsWhere(root, buildFailedAtOrAbove).isNotEmpty;
    // A dispose runs after the build pass, so its throw leaves the tree whole.
    final sound =
        (wasFailed.isEmpty || repairs) && (!_fired || fault == _Fault.dispose);
    final duplicates = _keysAtTwoPlaces();
    final certain = _keysAtTwoPlaces(certain: true);
    if (!unfinished) {
      _duplicateSince.removeWhere((key, _) => !duplicates.contains(key));
    }
    for (final key in duplicates) {
      _duplicateSince.putIfAbsent(key, () => _step);
    }

    if (duplicates.isEmpty) {
      if (sound && failed.isNotEmpty) {
        _fail('a repaired build is still failed');
      }
      // A finalize before the flush may build a parent that still declares
      // what the model of the last step had twice.
      if ((sound || !hadDuplicates) && errors.any(_isDuplicateKeyError)) {
        _fail('a key at one place was reported as a duplicate');
      }
      if (!unfinished) _checkMatchesModel();
      if (sound && !_fired) {
        final statesNow = _keyedCells();
        for (final MapEntry(:key, value: state) in statesBefore.entries) {
          final now = statesNow[key];
          if (now != null && !identical(now, state)) {
            _fail('the component keyed $key lost its state');
          }
        }
      }
    } else if (sound &&
        !_fired &&
        certain.any((key) => _duplicateSince[key]! > _lastDuplicateError)) {
      _fail('a key at two places was never reported: $_duplicateSince');
    }
  }

  /// Runs every step and takes the tree down.
  void run() {
    _mount();
    while (_step < _maxSteps && random.nextInt(8) > 0) {
      _step++;
      _takeStep();
    }

    _step++;
    if (mode == LifecycleMode.throws && _chance(3)) {
      _armed = _pick(const [_Fault.dispose, _Fault.deactivate]);
      _reachesLeft = random.nextInt(4);
    }
    _record('unmount');
    owner.unmountRoot();
    final reported = _takeReported(takenDown: true);
    if (reported.length > 1) _fail('one fault, more reports: $reported');
    if (root.mounted) _fail('the root is mounted after unmountRoot');
    _checkStateCounts();
    if (_liveStates.isNotEmpty) _fail('a state was never disposed');
  }
}

void main() {
  void runSeeds(LifecycleMode mode) {
    for (var seed = 0; seed < _seedCount; seed++) {
      LifecycleRun(Random(seed), mode, 'seed $seed').run();
    }
  }

  test(
    'the tree is what the model declares after every flush, and a moved '
    'key keeps its state',
    () => runSeeds(LifecycleMode.flushes),
  );

  test(
    'the tree is what the model declares after a throw, but for the stand-in '
    'of what failed, and wholly once that is built again',
    () => runSeeds(LifecycleMode.throws),
  );

  test(
    'the tree is what the model declares after direct updates of the root '
    'mixed with flushes',
    () => runSeeds(LifecycleMode.directUpdates),
  );
}
