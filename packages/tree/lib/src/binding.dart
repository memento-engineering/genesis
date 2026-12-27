/// EXPERIMENTAL: this API may change before 1.0.
library;

import 'dart:async';

import 'package:meta/meta.dart';

import 'build_context.dart';
import 'build_owner.dart';
import 'component.dart';
import 'element.dart';
import 'error_details.dart';
import 'inherited.dart';
import 'render_tree.dart';

/// Drives a tree frame by frame: build, then render, then paint.
///
/// A binding stands outside the tree, on one [BuildOwner]. It claims the
/// owner's [BuildOwner.onNeedsFlush], so one owner has one binding and
/// nothing else calls [BuildOwner.flush] on it. Every renderer mounted in the
/// tree registers its [RenderOwner] here, so one owner serves any number of
/// renderers.
///
/// A frame runs three steps, in this order:
///
/// 1. **Build.** [BuildOwner.flush]: the dirty elements build, and what the
///    build dropped is unmounted.
/// 2. **Render.** Each registered [RenderOwner] brings its render tree up to
///    date, in the order the owners registered.
/// 3. **Paint.** Each [RenderOwner] whose tree changed paints.
///
/// The first mark after a frame schedules the next one in a microtask.
/// [pump] runs a frame at once, which is what a test calls. While
/// [framesEnabled] is false a mark schedules none and leaves a frame owed, and
/// [pump] still runs one.
///
/// A build, a render step, a paint step or a mark held with [deferMark] that
/// throws is reported to [BuildOwner.reportError], and the frame goes on. A
/// stand-in is put where a build failed, and the rest of the tree is built,
/// rendered and painted in that frame. When a render or paint step
/// throws, the other renderers get their turn and nothing is drawn in its
/// place. A frame in which an error was reported schedules at most one
/// follow-up frame, for what was marked during it, and a follow-up in which
/// one is reported too schedules none. A build that failed is no mark: nothing
/// builds it again by itself. See [pump].
///
/// The errors the tree caught during [pump], [attachRoot], [detachRoot] or
/// [dispose] are delivered to [BuildOwner.reportError] as the last thing that
/// call does, and not by the owner in the middle of it.
///
/// ```dart
/// final binding = TreeBinding();
/// binding.attachRoot(const App());
/// ```
///
/// The binding provides itself to the tree it mounts. A renderer's root
/// finds it with [maybeOf] when it mounts.
class TreeBinding {
  /// Creates a binding on [owner], or on a new owner.
  ///
  /// Throws [StateError] when [owner]'s [BuildOwner.onNeedsFlush] is claimed
  /// already, by another binding or by a driver of its own.
  TreeBinding({BuildOwner? owner}) : owner = owner ?? BuildOwner() {
    if (this.owner.onNeedsFlush != null) {
      throw StateError(
        'TreeBinding created on a BuildOwner whose onNeedsFlush is claimed '
        'already. One owner has one driver: a binding, or one callback set '
        'by hand, never both.',
      );
    }
    this.owner.onNeedsFlush = _ownerNeedsFlush;
    // Work that was owed before there was anybody to tell.
    if (this.owner.needsFlush) scheduleFrame();
  }

  /// The owner this binding drives.
  final BuildOwner owner;

  /// The binding that mounted the tree [context] is in, or null when the
  /// tree was mounted on a bare [BuildOwner].
  ///
  /// Registers a dependency, as every lookup of a value that is kept does, so
  /// call it from a build, from `State.didChangeDependencies` or from an
  /// element's `mount`. The binding is the same for as long as the tree is
  /// mounted.
  static TreeBinding? maybeOf(BuildContext context) =>
      context.dependOnInheritedValueOfExactType<_BindingRef>()?.binding;

  /// Package-internal: the binding above [element], looked up without a
  /// dependency. The root of a render tree uses it: the binding of a tree
  /// never changes, and a dependency would rebuild that root each time a
  /// `GlobalKey` moves it.
  @internal
  static TreeBinding? above(Element element) =>
      element.getInheritedValueOfExactType<_BindingRef>()?.binding;

  /// The binding that mounted the tree [context] is in.
  ///
  /// Throws [StateError] when the tree was mounted on a bare [BuildOwner].
  /// See [maybeOf] for where it may be called.
  static TreeBinding of(BuildContext context) {
    final binding = maybeOf(context);
    if (binding == null) {
      throw StateError(
        'TreeBinding.of() found no binding above element '
        '${context.elementId}. Mount the tree with TreeBinding.attachRoot().',
      );
    }
    return binding;
  }

  Element? _root;
  bool _disposed = false;

  /// The element of the root component, or null when none is attached.
  ///
  /// It is the element of the component given to [attachRoot], not of the
  /// wrapper the binding puts around it.
  Element? get rootElement {
    Element? child;
    _root?.visitChildren((element) => child = element);
    return child;
  }

  /// Mounts [root] as the root of the tree and runs one frame, so a renderer
  /// in it has painted once when this returns.
  ///
  /// Throws [StateError] when a root is attached already. A build that throws
  /// does not fail the mount: a stand-in takes its place, it is reported, and
  /// this returns. The mount throws when an error reaches the
  /// root with no element on its way that holds it, as [BuildOwner.mountRoot]
  /// describes: from the `State.initState` of the root, for example. Then
  /// nothing stays mounted and the error is rethrown. When the mount succeeds
  /// and a render or paint step of the first frame throws, that is reported
  /// and this returns. What [pump] throws leaves this call too, and the root
  /// stays attached.
  ///
  /// The errors the tree caught during the mount are delivered with those of
  /// the first frame, when that frame is over. An override of
  /// [BuildOwner.reportError] that throws is an error of that frame, so the
  /// root stays attached. A mount that throws delivers nothing, and what was
  /// reported during it is dropped.
  void attachRoot(Component root) {
    _checkNotDisposed('attachRoot');
    if (_root != null) {
      throw StateError(
        'TreeBinding.attachRoot() called with a root attached already. Call '
        'detachRoot() first.',
      );
    }
    if (owner.hasRoot) {
      throw StateError(
        'TreeBinding.attachRoot() called on an owner that holds a root the '
        'binding did not mount. Call BuildOwner.unmountRoot() first.',
      );
    }
    _checkNotRunning('attachRoot');
    final marksBefore = _marks.length;
    var mounted = false;
    _building = true;
    // The first frame delivers what is reported during the mount.
    owner.holdsReports = true;
    try {
      _root = owner.mountRoot(
        _BindingScope(value: _BindingRef(this), child: root),
      );
      mounted = true;
    } catch (_) {
      // Nothing stayed mounted, so what the mount marked is gone with it.
      if (_marks.length > marksBefore) {
        _marks.removeRange(marksBefore, _marks.length);
      }
      _frameRequested = false;
      rethrow;
    } finally {
      _building = false;
      owner.holdsReports = false;
      // No frame follows a mount that threw. The owner waits for a flush
      // before it announces again, so one it announced to gets its frame.
      if (!mounted && _ownerAnnounced) {
        _ownerAnnounced = false;
        scheduleFrame();
      }
    }
    pump();
  }

  /// Takes the tree down: every element is unmounted, and every renderer in
  /// it has unregistered when this returns.
  ///
  /// Does nothing to the tree when no root is attached. The whole tree comes
  /// down even when a `State.deactivate` or a `State.dispose` throws: each
  /// such error is delivered to [BuildOwner.reportError] in a report of its
  /// own, and none is thrown.
  ///
  /// The errors the tree caught are delivered last, when the tree is down.
  /// Only an error that an override of [BuildOwner.reportError] throws leaves
  /// this call.
  void detachRoot() {
    _checkNotRunning('detachRoot');
    // The owner may have another driver by now.
    if (_disposed) return;
    _takeDown();
  }

  /// Takes the tree down and gives the owner's [BuildOwner.onNeedsFlush]
  /// back. A frame that is still scheduled does not run.
  ///
  /// The whole tree comes down and each error of a `State.deactivate` or a
  /// `State.dispose` is delivered to [BuildOwner.reportError], as
  /// [detachRoot] describes. That happens last, when the binding is disposed,
  /// and only an error that an override throws leaves this call. A second
  /// call does nothing.
  void dispose() {
    if (_disposed) return;
    _checkNotRunning('dispose');
    _takeDown(disposing: true);
  }

  // Unmounts the root, if there is one, and delivers the reports when that is
  // over. When [disposing], the binding is disposed before they are delivered.
  void _takeDown({bool disposing = false}) {
    Object? firstError;
    StackTrace? firstStackTrace;
    void keep(Object error, StackTrace stackTrace) {
      firstError ??= error;
      firstStackTrace ??= stackTrace;
    }

    // The tree that a follow-up was for is going.
    _followsReport = false;
    _detaching = true;
    owner.holdsReports = true;
    try {
      if (_root != null) {
        try {
          owner.unmountRoot();
        } catch (error, stackTrace) {
          keep(error, stackTrace);
        }
        _root = null;
      }
      if (disposing) {
        _disposed = true;
        _frameScheduled = false;
        _marks.clear();
        if (owner.onNeedsFlush == _ownerNeedsFlush) owner.onNeedsFlush = null;
      }
      owner.deliverReports('the tree is being taken down', keep);
    } finally {
      _detaching = false;
      owner.holdsReports = false;
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStackTrace!);
    }
  }

  // --- Renderers ---

  final List<RenderOwner> _renderOwners = [];

  /// Package-internal: registers [renderOwner], whose render tree this
  /// binding brings up to date and paints in every frame from now on.
  ///
  /// Called by the root of a render tree when it mounts.
  @internal
  void addRenderOwner(RenderOwner renderOwner) {
    assert(
      !_renderOwners.contains(renderOwner),
      'addRenderOwner() called twice with the same RenderOwner.',
    );
    _renderOwners.add(renderOwner);
    // A tree that mounts in the build step is shown by the frame that runs;
    // one that mounts at any other time, by the next.
    if (!_building) scheduleFrame();
  }

  /// Package-internal: removes [renderOwner]. Called by the root of a render
  /// tree when it unmounts.
  @internal
  void removeRenderOwner(RenderOwner renderOwner) {
    _renderOwners.remove(renderOwner);
  }

  /// Package-internal: schedules a frame for work that the tree of
  /// [renderOwner] owes: a paint a render object asked for, when [forPaint],
  /// or a children list to make again.
  ///
  /// Inside a frame it schedules nothing: the frame takes the work, or sees
  /// when it is over that the work is still owed. It notes a request that
  /// came after the step that would have served it had begun.
  @internal
  void renderTreeNeedsFrame(RenderOwner renderOwner, {required bool forPaint}) {
    if (_inFrame) {
      final begun = forPaint ? _pastPaint : _pastRender;
      if (begun.contains(renderOwner)) _markedLate.add(renderOwner);
      return;
    }
    if (!_building && !_detaching) scheduleFrame();
  }

  // What the running frame did with each render owner: whose render step and
  // whose paint step has begun, whose step threw, and whose tree was marked
  // after the step that serves such a mark had begun. When a step threw, only
  // a late mark tells work that was asked for from work the step left owed.
  final Set<RenderOwner> _pastRender = Set.identity();
  final Set<RenderOwner> _pastPaint = Set.identity();
  final Set<RenderOwner> _failed = Set.identity();
  final Set<RenderOwner> _markedLate = Set.identity();

  // True when the owner announced a mark that no build step has followed.
  bool _ownerAnnounced = false;

  // The owner announces a mark. Inside a frame, and while the root mounts,
  // no frame is asked for at once: the build step that follows may take the
  // mark. The owner announces once and then waits for a flush, so an
  // announcement that no build step followed is answered with a frame when
  // the running one is over, or no later mark would ever be announced.
  void _ownerNeedsFlush() {
    if (_inFrame || _building) {
      _ownerAnnounced = true;
      return;
    }
    scheduleFrame();
  }

  // --- Frames ---

  bool _frameScheduled = false;
  bool _inFrame = false;
  bool _detaching = false;

  bool _framesEnabled = true;

  // True when a frame was asked for, or withdrawn, while frames were disabled
  // and none has run since.
  bool _frameOwed = false;

  // How often a scheduled frame was withdrawn. A microtask that was queued
  // before a withdrawal runs no frame.
  int _withdrawals = 0;

  // True when a frame was asked for while one ran.
  bool _frameRequested = false;

  // True when the next frame is the follow-up of one that reported an error.
  bool _followsReport = false;

  // True while the build step of a frame, or the mount of the root, runs.
  bool _building = false;

  /// Whether this binding schedules frames by itself. True by default.
  ///
  /// Set it to false when the artifact is read only now and then, and call
  /// [pump] before each read. While it is false, everything that would
  /// schedule a frame leaves one owed instead: a mark, a paint a render object
  /// asks for, a call of [scheduleFrame], and the work a frame left over.
  /// [pump] still runs a frame, and so does [attachRoot], which has painted
  /// once when it returns. A mark held with [deferMark] still runs in its
  /// microtask, so elements become dirty as changes arrive.
  ///
  /// Setting it to false withdraws a frame that is scheduled and has not run:
  /// it does not run, and is owed. Setting it to true schedules one frame when
  /// one is owed, or when a build, a children list or a paint is, and none
  /// otherwise. Set to true from inside a frame, or while [attachRoot] mounts
  /// the root, it schedules none at once: that frame, or the first one, takes
  /// the work and schedules the next for what it leaves.
  ///
  /// Turning it off and on does not lift the bound on follow-up frames that
  /// [pump] describes. Setting it to the value it has, or after [dispose],
  /// does nothing.
  bool get framesEnabled => _framesEnabled;
  set framesEnabled(bool value) {
    if (_disposed || value == _framesEnabled) return;
    _framesEnabled = value;
    if (!value) {
      if (!_frameScheduled) return;
      _frameScheduled = false;
      _withdrawals++;
      _frameOwed = true;
      return;
    }
    // The frame that runs, or the first frame of the mount, takes the work
    // and schedules the next one for what it leaves.
    if (_inFrame || _building) return;
    final owed =
        _frameOwed ||
        owner.needsFlush ||
        _renderOwners.any(
          (renderOwner) => renderOwner.needsFlush || renderOwner.needsPaint,
        );
    _frameOwed = false;
    if (owed) scheduleFrame();
  }

  /// Schedules one frame in a microtask, unless one is scheduled already.
  ///
  /// While [framesEnabled] is false it schedules none and leaves a frame owed.
  /// The next [pump] serves it, or the frame that is scheduled when
  /// [framesEnabled] is set to true.
  ///
  /// The binding schedules one itself for every mark the owner announces
  /// and for every paint a render object asks for. Call it for a change
  /// that neither sees.
  ///
  /// A call made while a frame runs schedules the next frame when that one
  /// is over. In a frame in which an error is reported the call counts as a
  /// mark: it schedules the one follow-up frame. That holds for a frame in
  /// which a build failed too. In a follow-up in which an error is reported
  /// too, and in a frame that throws, it schedules none, and the call is to be
  /// made again. A call made while [attachRoot] mounts
  /// the root is served by the frame [attachRoot] runs.
  void scheduleFrame() {
    if (_frameScheduled || _disposed) return;
    if (_inFrame || _building) {
      _frameRequested = true;
      return;
    }
    if (!_framesEnabled) {
      _frameOwed = true;
      return;
    }
    _frameScheduled = true;
    final withdrawals = _withdrawals;
    scheduleMicrotask(() {
      // A pump() since then has run the frame this was scheduled for, or the
      // frame was withdrawn.
      if (!_frameScheduled || _disposed) return;
      if (withdrawals != _withdrawals) return;
      pump();
    });
  }

  /// Runs one frame now: build, render, paint.
  ///
  /// It runs one also while [framesEnabled] is false, and that frame serves
  /// what was owed.
  ///
  /// **What it reports.** A build, a render step, a paint step or a mark held
  /// with [deferMark] that throws is reported to [BuildOwner.reportError], one
  /// report for each, and so is a [GlobalKey] left at two places. The report
  /// of a step names the element of the root of that render tree and those
  /// above it in [TreeErrorDetails.elements], so two documents on one binding
  /// can be told apart. The render and paint steps run also when a build
  /// failed, and show the tree with a stand-in where it failed. Every other
  /// renderer and every other mark still gets its turn, and nothing is drawn
  /// in place of a paint that threw. These reports, and those of the errors
  /// the tree caught, are delivered last, after the paint step, also in a
  /// frame that throws. All of them are delivered when this returns.
  ///
  /// **What it throws**, once the frame is over, and the first of them only:
  ///
  /// - What [BuildOwner.flush] throws, which is no error of a build: that is
  ///   reported. A flush throws when it is refused, or when a subclass of the
  ///   owner throws from it. No renderer is brought up to date or painted
  ///   then, and the next frame makes every children list again.
  /// - What an override of [BuildOwner.reportError] throws. The reports that
  ///   are left are still delivered.
  /// - A [StateError] when it is called from inside a frame, or while the
  ///   tree is being mounted or taken down. No frame runs then.
  ///
  /// **What it schedules.** A fault that happens every time never loops, but
  /// for the long chain of held marks described last:
  ///
  /// - A frame that reports no error and leaves a build or a paint owed
  ///   schedules the next one.
  /// - A frame in which an error is reported schedules one follow-up frame
  ///   when something was marked during it that it did not serve: by a
  ///   painter, by an override of [BuildOwner.reportError], or by a call of
  ///   [scheduleFrame]. What a step that threw left undone is no mark and
  ///   asks for no frame, and neither is a build that failed.
  /// - A follow-up in which an error is reported too schedules none, and
  ///   neither does a frame that throws. What they leave stays owed and is
  ///   served by the next frame that is asked for from outside.
  ///
  /// While [framesEnabled] is false none of these schedules a frame. Where one
  /// would be scheduled it is owed instead, and after a frame in which an error
  /// was reported the next is an ordinary frame and no follow-up. A follow-up
  /// in which an error is reported too, and a frame that throws, leave none
  /// owed for a call of [scheduleFrame] made in them, as they schedule none
  /// while it is true: the call is to be made again.
  ///
  /// A mark held with [deferMark] while a frame runs that throws or reports
  /// runs inside that frame, so it asks for no frame of its own. So does a
  /// mark that this one holds in turn. A longer chain waits for its microtask,
  /// and what is marked there asks for an ordinary frame, outside this bound.
  void pump() {
    _checkNotDisposed('pump');
    _checkNotRunning('pump');
    _frameScheduled = false;
    _frameOwed = false;
    _frameRequested = false;
    final isFollowUp = _followsReport;
    _followsReport = false;
    _pastRender.clear();
    _pastPaint.clear();
    _failed.clear();
    _markedLate.clear();
    _inFrame = true;
    owner.holdsReports = true;
    final filedBefore = owner.filedReports;
    bool reported() => owner.filedReports != filedBefore;
    Object? firstError;
    StackTrace? firstStackTrace;
    void keep(Object error, StackTrace stackTrace) {
      firstError ??= error;
      firstStackTrace ??= stackTrace;
    }

    try {
      // Marks that were waiting for a moment when nothing builds.
      _runMarks();

      // 1. Build.
      List<Element>? rebuilt;
      _building = true;
      try {
        rebuilt = owner.flush();
        // A reconcile stopped part way, or a parent was built since the last
        // frame to get its child back: that list does not tell all of it.
        if (owner.takeListsLost()) _listsLost = true;
      } catch (error, stackTrace) {
        keep(error, stackTrace);
        // A call that was refused, or an override that threw. The list of
        // what this build rebuilt is lost.
        _listsLost = true;
      } finally {
        _building = false;
        // The flush that just ran answers every announcement made before
        // it. One made by a disposal at its end is for the next flush: the
        // owner waits for that flush before it announces again, so it gets
        // its frame even if a direct update builds the element first.
        _ownerAnnounced = owner.needsFlush;
      }
      // What arrived while the tree was building builds in the next frame.
      _runMarks();

      if (rebuilt != null) {
        // Read in a closure, where [rebuilt] is not known to be non-null.
        final rebuiltElements = rebuilt;
        // 2. Render. An owner may register or leave while the step runs.
        final renderOwners = List.of(_renderOwners);
        final listsLost = _listsLost;
        _listsLost = false;
        for (final renderOwner in renderOwners) {
          if (!_renderOwners.contains(renderOwner)) continue;
          _runStep(renderOwner, 'render', () {
            if (listsLost) {
              // The lists are made in this frame: the call buys no other.
              final requested = _frameRequested;
              renderOwner.markAllChildrenDirty();
              _frameRequested = requested;
            }
            _pastRender.add(renderOwner);
            renderOwner.flush(rebuiltElements);
          });
        }

        // 3. Paint.
        for (final renderOwner in renderOwners) {
          if (!_renderOwners.contains(renderOwner)) continue;
          _pastPaint.add(renderOwner);
          _runStep(renderOwner, 'paint', () {
            if (renderOwner.needsPaint) renderOwner.paint();
          });
        }
      }

      // Deliver the reports. In a frame that threw or reported, the marks
      // that wait run first, inside the frame, so that they ask for no frame
      // of their own: a painter that writes a notifier and throws does not
      // loop. That may turn out only in the delivery, and a report handler
      // may defer a mark, so go round while marks wait, and always deliver
      // after them. Once marks have run here, one that such a mark deferred
      // waits for its microtask, so a mark that defers itself again cannot
      // hold the frame.
      var marksRan = false;
      while (true) {
        var waiting = 0;
        if ((firstError != null || reported()) && _marks.isNotEmpty) {
          _runMarks();
          if (marksRan) waiting = _marks.length;
          marksRan = true;
        }
        owner.deliverReports('a frame is running', keep);
        if (firstError == null && !reported()) break;
        if (_marks.length <= waiting) break;
      }
    } finally {
      _inFrame = false;
      owner.holdsReports = false;
    }
    if (firstError != null || (reported() && isFollowUp)) {
      // Nothing is retried by itself. The owner announces once and then
      // waits for a flush: whatever it announced to this frame, in a mark
      // or in a disposal at the end of the flush, it is told to announce
      // the next mark.
      _frameRequested = false;
      _ownerAnnounced = false;
      if (!_disposed && owner.onNeedsFlush == _ownerNeedsFlush) {
        owner.onNeedsFlush = _ownerNeedsFlush;
      }
      if (firstError != null) {
        Error.throwWithStackTrace(firstError!, firstStackTrace!);
      }
      return;
    }
    if (reported()) {
      if (_markedInFrame) {
        scheduleFrame();
        // With frames disabled none was scheduled: the next is an ordinary one.
        _followsReport = _frameScheduled;
      }
      return;
    }
    // Work the frame left: a mark made while it ran, a paint asked for
    // after its tree had painted.
    if (_frameRequested ||
        _ownerAnnounced ||
        owner.needsFlush ||
        _renderOwners.any(
          (renderOwner) => renderOwner.needsFlush || renderOwner.needsPaint,
        )) {
      scheduleFrame();
    }
  }

  // Whether something was marked during the frame that just ran that it did
  // not serve. What a step that threw left owed is no mark, unless its tree
  // was marked too late for that step.
  bool get _markedInFrame =>
      _frameRequested ||
      _ownerAnnounced ||
      owner.needsFlush ||
      _renderOwners.any(
        (renderOwner) =>
            (renderOwner.needsFlush || renderOwner.needsPaint) &&
            (!_failed.contains(renderOwner) ||
                _markedLate.contains(renderOwner)),
      );

  // Runs [step], the step of [renderOwner] that [name] names. When it throws,
  // the error is filed with the chain of the root element of that render tree.
  void _runStep(RenderOwner renderOwner, String name, VoidCallback step) {
    // Made before the step. One that drops its own root, or an element above
    // it, cuts the way up from there.
    final root = rootElementOf(renderOwner);
    final chain = root == null
        ? const <String>[]
        : describeElementChain(root, parentOf(root));
    try {
      step();
    } catch (error, stackTrace) {
      _failed.add(renderOwner);
      _file(
        error,
        stackTrace,
        'running the $name step of ${renderOwner.runtimeType}',
        chain,
      );
    }
  }

  // Files the report of an error that a step or a held mark threw.
  void _file(
    Object error,
    StackTrace stackTrace,
    String context, [
    List<String> elements = const [],
  ]) => owner.fileError(
    TreeErrorDetails(
      exception: error,
      stack: stackTrace,
      library: 'genesis_tree',
      context: context,
      elements: elements,
    ),
  );

  // True when the lists of what was rebuilt do not tell all of it, until a
  // render step has made every children list again.
  bool _listsLost = false;

  // --- Marks that arrive during a build ---

  final List<VoidCallback> _marks = [];
  bool _marksScheduled = false;

  /// Runs [mark], which marks elements for rebuild, at a moment when no
  /// element is building.
  ///
  /// A [mark] that arrives during the build step of a frame is held and runs
  /// when that step is over, so what it marks builds in the next frame. At
  /// any other time it runs in a microtask, or before or after the build
  /// step of a frame when that comes first. It never runs inside this call.
  ///
  /// A [mark] that throws is reported to [BuildOwner.reportError], and the
  /// marks held after it still run. In a frame the report is delivered with
  /// the others of that frame. In a microtask it is delivered when every held
  /// mark has run, and only what an override of [BuildOwner.reportError]
  /// throws reaches the zone.
  ///
  /// A change that arrives from outside the tree may arrive while an element
  /// is building, as when some build writes to a notifier. Marking its
  /// dependents at once would mark elements the running build has passed
  /// already, which the owner refuses.
  void deferMark(VoidCallback mark) {
    if (_disposed) return;
    _marks.add(mark);
    // The build step that is running takes it when it is over.
    if (_building || _marksScheduled) return;
    _marksScheduled = true;
    scheduleMicrotask(() {
      _marksScheduled = false;
      if (_disposed || _building || _marks.isEmpty) return;
      _runMarks();
      Object? firstError;
      StackTrace? firstStackTrace;
      owner.deliverReports('an error of a held mark is being reported', (
        error,
        stackTrace,
      ) {
        firstError ??= error;
        firstStackTrace ??= stackTrace;
      });
      if (firstError != null) {
        Error.throwWithStackTrace(firstError!, firstStackTrace!);
      }
    });
  }

  // Runs the marks that wait. Each runs even when one throws, and what they
  // throw is filed when all have run: a mark that runs a frame of its own
  // would deliver it early.
  void _runMarks() {
    if (_marks.isEmpty) return;
    final marks = List.of(_marks);
    _marks.clear();
    final errors = <(Object, StackTrace)>[];
    for (final mark in marks) {
      // A mark that disposed the binding ends the ones after it.
      if (_disposed) break;
      try {
        mark();
      } catch (error, stackTrace) {
        errors.add((error, stackTrace));
      }
    }
    for (final (error, stackTrace) in errors) {
      _file(error, stackTrace, 'running a mark that was held');
    }
  }

  void _checkNotRunning(String member) {
    final String? running;
    if (_inFrame) {
      running = 'a frame is running';
    } else if (_building) {
      running = 'the root is being mounted';
    } else if (_detaching) {
      running = 'the tree is being taken down';
    } else if (owner.isDelivering) {
      // By a call on the owner itself, such as a direct finalizeTree.
      running = 'a caught error is being reported';
    } else if (owner.isRunning) {
      // A reconcile outside a frame, such as a direct Element.update.
      running = 'an element is building or being unmounted';
    } else {
      running = null;
    }
    if (running != null) {
      throw StateError(
        'TreeBinding.$member() called while $running. Call it after that '
        'is over, for example from a microtask.',
      );
    }
  }

  void _checkNotDisposed(String member) {
    if (_disposed) {
      throw StateError('TreeBinding.$member() called after dispose().');
    }
  }
}

/// What the binding provides to the tree it mounted. A type of its own, so
/// that a provider of a `TreeBinding` somewhere in the tree is never taken
/// for the binding of that tree.
final class _BindingRef {
  const _BindingRef(this.binding);

  final TreeBinding binding;
}

final class _BindingScope extends InheritedComponent<_BindingRef> {
  const _BindingScope({required super.value, required super.child});

  // The binding of a tree never changes.
  @override
  bool updateShouldNotify(InheritedComponent<_BindingRef> oldComponent) =>
      false;

  @override
  InheritedElement<_BindingRef> createElement() => _BindingScopeElement(this);
}

final class _BindingScopeElement extends InheritedElement<_BindingRef> {
  _BindingScopeElement(_BindingScope super.component);

  // An error that reaches the wrapper met no holder on its way to the root,
  // so the root cannot mount, and attachRoot throws it.
  @override
  bool get holdsFailures => false;
}
