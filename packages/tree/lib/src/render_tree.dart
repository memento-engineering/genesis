/// EXPERIMENTAL: this API may change before 1.0.
library;

import 'package:meta/meta.dart';

import 'binding.dart';
import 'build_context.dart';
import 'component.dart';
import 'element.dart';
import 'error_component.dart';
import 'error_details.dart';
import 'key.dart';

/// A node of a render tree: what is shown for one [RenderComponent].
///
/// A render tree is the third tree, beside the components and the elements.
/// It only shows. Nothing reconciles against it and nothing reads it to
/// decide what runs: a renderer's painter walks it and produces an artifact,
/// such as a document or a frame of cells.
///
/// This base knows its [parent], its [children] and its [owner], and defines
/// no layout and no format. A renderer defines its own subclasses, which hold
/// what that renderer shows and call [markNeedsPaint] when it changes.
///
/// A render object holds no resource: nothing is started, awaited or
/// disposed. The element that created it drops it when it unmounts.
abstract class RenderObject {
  RenderObject? _parent;
  RenderOwner? _owner;
  int _depth = 0;
  List<RenderObject> _children = const [];

  // How often this object said that what it shows changed, and the owner it
  // last left with the count it had then. An object that comes back to that
  // owner with another count changed while the owner could not be told.
  int _changes = 0;
  RenderOwner? _leftOwner;
  int _changesWhenLeft = 0;

  /// The render object above this one, or null when there is none: for the
  /// root of a render tree, and for an object with no render object above it.
  ///
  /// An object beneath one that is in no render tree has a parent and no
  /// [owner].
  RenderObject? get parent => _parent;

  /// The owner of the render tree this object is in, or null when it is in
  /// none.
  RenderOwner? get owner => _owner;

  /// How far this object is below the root of its render tree. The root is
  /// at 0.
  int get depth => _depth;

  /// The render objects directly beneath this one, in the order of the
  /// elements that created them.
  ///
  /// The list is brought up to date in the render step of a frame, so a
  /// painter reads the tree as that step left it. It cannot be modified.
  List<RenderObject> get children => _children;

  /// Calls [visitor] for each of [children], in order.
  void visitChildren(void Function(RenderObject child) visitor) {
    for (final child in _children) {
      visitor(child);
    }
  }

  /// Says that what this object shows has changed, so its tree is painted:
  /// in the paint step of the frame that is running, or in a frame this call
  /// schedules when none is running or that step has passed.
  ///
  /// While the object is in no render tree there is nothing to paint. A tree
  /// it joins later is painted then.
  void markNeedsPaint() {
    _changes++;
    _owner?.requestPaint(this);
  }

  /// Whether [child] may stand directly beneath this object.
  ///
  /// A renderer's objects accept the objects of their own protocol. An
  /// element whose object is refused throws when it mounts. The base accepts
  /// every object.
  @protected
  bool acceptsChild(RenderObject child) => true;

  /// Called in the render step when [children] has been replaced by a list
  /// that differs from the one before. The tree is marked for paint already.
  ///
  /// A renderer that paints object by object decides here what the change
  /// costs: an object that lost a child may have to paint over what that
  /// child showed.
  @protected
  void childrenChanged() {}
}

/// A component that configures a [RenderObject].
///
/// It has two verbs. [createRenderObject] makes the object when the
/// component mounts, and [updateRenderObject] brings it up to date when the
/// component is replaced by another of the same type and key, or when a
/// value it read from the context has changed.
abstract class RenderComponent extends Component {
  /// Creates a render component, optionally [key]ed.
  const RenderComponent({super.key});

  @override
  RenderElement createElement();

  /// Creates the object that shows this component. Called once, when the
  /// component mounts.
  RenderObject createRenderObject(BuildContext context);

  /// Copies this component's configuration to [object], which an earlier
  /// component of the same type created.
  ///
  /// The object's own setters call [RenderObject.markNeedsPaint] for a value
  /// that differs, so an update that changes nothing paints nothing.
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject object,
  ) {}
}

/// The element of a [RenderComponent]. It creates the render object when it
/// mounts, updates it when its configuration changes, and attaches it under
/// the nearest render object above.
///
/// It finds that object by walking up from its own place: the nearest render
/// element above it is its render parent, however many other elements lie
/// between, and whether or not that element meant it as a child. A render
/// element with none above it is in no render tree and shows nothing.
///
/// A subclass that has children reconciles them itself, with [updateChild] or
/// [updateChildren], as any other element does.
///
/// A subclass that returns an owner from [createRenderOwner] is the root of
/// a render tree: it attaches under nothing, and registers the owner with
/// the [TreeBinding] of its tree.
///
/// When a `GlobalKey` moves a render element, its object leaves the children
/// of its old render parent and joins those of the new one, as the same
/// object.
abstract class RenderElement extends Element {
  /// Creates a render element configured by [component].
  RenderElement(RenderComponent super.component);

  RenderObject? _renderObject;
  RenderOwner? _rootOwner;
  TreeBinding? _binding;

  // The render element whose object this element's object stands beneath.
  RenderElement? _renderParent;

  /// The object this element created. It is the same object from mount to
  /// unmount.
  ///
  /// Protected: a render tree only shows, so nothing outside the element
  /// reaches a render object through an element or a context. A painter is
  /// handed the root by its [RenderOwner].
  @protected
  RenderObject get renderObject => _renderObject!;

  /// Override to make this element the root of a render tree: return the
  /// owner of that tree. Called once, when the element mounts.
  ///
  /// The default returns null, for an element that attaches under the render
  /// object above it.
  @protected
  RenderOwner? createRenderOwner() => null;

  /// The render object of the nearest render element above this element, of
  /// any renderer, or null when there is none.
  ///
  /// For the root of a render tree it is the object the tree stands inside,
  /// which a renderer reads to refuse a place: from [createRenderOwner] when
  /// the root mounts, and from [activate] when a [GlobalKey] moves it.
  ///
  /// Throws [StateError] on an element that is inactive, which has no place
  /// in the tree to read from.
  @protected
  RenderObject? enclosingRenderObject() {
    if (mounted && !active) {
      throw inactiveElementError(this, 'enclosingRenderObject()');
    }
    return _nearestAbove(this)?._renderObject;
  }

  // The nearest render element above [element], or null when there is none.
  static RenderElement? _nearestAbove(Element element) {
    var ancestor = parentOf(element);
    while (ancestor != null && ancestor is! RenderElement) {
      ancestor = parentOf(ancestor);
    }
    return ancestor as RenderElement?;
  }

  /// Creates the render object and attaches it. A subclass with children
  /// mounts them in its override, after `super.mount`.
  ///
  /// Throws [StateError] when the render object above does not accept this
  /// element's object, and when this element is the root of a render tree
  /// and its tree has no [TreeBinding].
  @override
  @mustCallSuper
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    final object = (component as RenderComponent).createRenderObject(context);
    final rootOwner = createRenderOwner();
    if (rootOwner == null) {
      _attach(object);
      _renderObject = object;
      return;
    }
    final binding = TreeBinding.above(this);
    if (binding == null) {
      throw StateError(
        '$runtimeType is the root of a render tree and found no TreeBinding '
        'above it. A render tree is brought up to date and painted by a '
        'binding: mount the tree with TreeBinding.attachRoot().',
      );
    }
    _renderObject = object;
    _rootOwner = rootOwner;
    _binding = binding;
    object._owner = rootOwner;
    rootOwner._attachRoot(
      this,
      ({required forPaint}) =>
          binding.renderTreeNeedsFrame(rootOwner, forPaint: forPaint),
    );
    binding.addRenderOwner(rootOwner);
  }

  @override
  @mustCallSuper
  void update(Component newComponent) {
    try {
      super.update(newComponent);
    } catch (_) {
      // The reconcile may have moved children before it threw. The list is
      // owed, and made by the next frame that is asked for.
      _renderObject?._owner?._dirtyChildren.add(this);
      rethrow;
    }
  }

  /// Brings the render object up to date with the component. A subclass with
  /// children reconciles them in its override, and calls `super`.
  @override
  @mustCallSuper
  void performRebuild() {
    (component as RenderComponent).updateRenderObject(context, renderObject);
    // Its children may have changed their order without one mounting.
    _renderObject?._owner?._markChildren(this);
  }

  @override
  @mustCallSuper
  void activate() {
    super.activate();
    if (_rootOwner == null) _attach(renderObject);
  }

  @override
  @mustCallSuper
  void deactivate() {
    final object = _renderObject;
    if (_rootOwner == null && object != null) _detach(object);
    super.deactivate();
  }

  @override
  @mustCallSuper
  void unmount() {
    final object = _renderObject;
    // Still attached when an override of deactivate threw before `super`.
    if (object != null && _renderParent != null) _detach(object);
    final rootOwner = _rootOwner;
    if (rootOwner != null) {
      // The handle taken at mount: nothing is looked up from here.
      _binding?.removeRenderOwner(rootOwner);
      rootOwner._detachRoot();
      _renderObject?._owner = null;
      _rootOwner = null;
      _binding = null;
    }
    super.unmount();
  }

  // Attaches [object] under the nearest render object above this element.
  void _attach(RenderObject object) {
    // Still attached when an override of deactivate threw before `super`.
    if (_renderParent != null) _detach(object);
    final parent = _nearestAbove(this);
    // A render element with no render element above it is in no render
    // tree: it is built and reconciled like any other, and shows nothing.
    if (parent == null) return;
    final parentObject = parent.renderObject;
    if (!parentObject.acceptsChild(object)) {
      throw StateError(
        '${object.runtimeType} cannot stand beneath '
        '${parentObject.runtimeType}: a render object attaches only under '
        'an object of its own renderer. $runtimeType is mounted beneath '
        '${parent.runtimeType}; put a root of its own renderer between '
        'them.',
      );
    }
    _renderParent = parent;
    final owner = parentObject._owner;
    object
      .._parent = parentObject
      .._owner = owner
      .._depth = parentObject._depth + 1;
    if (owner == null) return;
    // The parent's list gains this object. This element's own list may be
    // out of date too: nothing kept it while it was in no tree.
    owner
      .._markChildren(parent)
      .._markChildren(this);
    // An object that comes back to the place it left changes no list. What
    // it shows may still have changed while this owner could not be told.
    if (!identical(object._leftOwner, owner) ||
        object._changesWhenLeft != object._changes) {
      owner.requestPaint(object);
    }
    object._leftOwner = null;
  }

  // Takes [object] out from under its render parent.
  void _detach(RenderObject object) {
    final parent = _renderParent;
    final owner = object._owner;
    _renderParent = null;
    object
      .._parent = null
      .._owner = null
      .._depth = 0;
    if (owner == null) return;
    object
      .._leftOwner = owner
      // With a paint owed, the owner may not have shown the object as it is
      // now, and may forget it once it is gone: it is told on return.
      .._changesWhenLeft = owner._needsPaint ? -1 : object._changes;
    owner._dirtyChildren.remove(this);
    // Parents leave the tree before their children. One that has left has
    // no list to bring up to date.
    if (parent != null && identical(parent._renderObject?._owner, owner)) {
      owner._markChildren(parent);
    }
  }

  // The render elements directly beneath this one, in element order. Other
  // elements between are passed through. The root of another render tree is
  // not a child, and neither is anything beneath it.
  List<RenderElement> _collectChildren() {
    final out = <RenderElement>[];
    void visit(Element element) {
      element.visitChildren((child) {
        if (child is RenderElement) {
          if (identical(child._renderParent, this)) out.add(child);
        } else {
          visit(child);
        }
      });
    }

    visit(this);
    return out;
  }

  // Hands the object the render objects of [elements], its render children
  // as [_collectChildren] found them, when that list differs from its own.
  void _updateChildren(List<RenderElement> elements) {
    final object = renderObject;
    final previous = object._children;
    var same = elements.length == previous.length;
    for (var i = 0; same && i < elements.length; i++) {
      same = identical(elements[i]._renderObject, previous[i]);
    }
    if (same && !_hookOwed) return;
    if (!same) {
      object._children = List.unmodifiable([
        for (final element in elements) element.renderObject,
      ]);
      object._owner?._treeChanged();
    }
    // Owed until it returns: a hook that threw runs again in the next frame
    // that is asked for, though the list is the same by then.
    _hookOwed = true;
    object.childrenChanged();
    _hookOwed = false;
  }

  // Whether childrenChanged has yet to return for the list the object holds.
  bool _hookOwed = false;
}

/// Package-internal: the owner of the render tree that [element] stands in, or
/// null when no root of one is above it.
///
/// It is read at the root element, so it is right also while the elements
/// between are inactive, whose render objects are in no tree then.
@internal
RenderOwner? renderOwnerAbove(Element element) {
  for (var above = parentOf(element); above != null; above = parentOf(above)) {
    if (above is RenderElement && above._rootOwner != null) {
      return above._rootOwner;
    }
  }
  return null;
}

/// Package-internal: whether [element] is the root of a render tree.
@internal
bool isRenderTreeRoot(Element element) =>
    element is RenderElement && element._rootOwner != null;

/// Package-internal: whether [owner] is the one [renderOwnerAbove] finds.
@internal
bool standsUnderRenderOwner(Element element, RenderOwner? owner) =>
    identical(renderOwnerAbove(element), owner);

/// Package-internal: what [owner] puts in place of the part whose failure
/// [details] reports, or an [ErrorComponent] when there is no owner to ask.
@internal
Component errorComponentFrom(RenderOwner? owner, TreeErrorDetails details) =>
    owner?.buildErrorComponent(details) ?? ErrorComponent(details);

/// Package-internal: the element of the root of the render tree that [owner]
/// holds, or null before that element has mounted and after it has unmounted.
@internal
RenderElement? rootElementOf(RenderOwner owner) => owner._rootElement;

/// Holds one render tree and what in it is out of date, and paints it.
///
/// The root of a render tree creates its owner and registers it with the
/// [TreeBinding], which calls [flush] in the render step of every frame and
/// [paint] in the paint step of a frame in which the tree changed.
///
/// A renderer subclasses it and paints in [performPaint]. One with passes of
/// its own, such as layout, also overrides [flush] to run them after
/// `super.flush`.
abstract class RenderOwner {
  /// Creates an owner that holds no tree until the root element that created
  /// it mounts.
  RenderOwner();

  RenderElement? _rootElement;
  void Function({required bool forPaint})? _requestFrame;
  bool _needsPaint = false;
  bool _allChildrenDirty = false;

  // The render elements whose list of children may be out of date.
  final Set<RenderElement> _dirtyChildren = Set.identity();

  /// The root of the render tree, or null before the root element has
  /// mounted and after it has unmounted.
  RenderObject? get root => _rootElement?._renderObject;

  /// Whether a children list is owed: [flush] has work to do. False while
  /// the root element is out of the element tree.
  bool get needsFlush =>
      (_allChildrenDirty || _dirtyChildren.isNotEmpty) &&
      (_rootElement?.active ?? false);

  /// Called in the render step for each element the build step rebuilt from
  /// its dirty queue that is not a render element and stands in this tree,
  /// with the render object [above] it. A render element that was rebuilt is
  /// told through its component's `updateRenderObject`.
  ///
  /// A renderer overrides it to note that its tree was built again, though
  /// perhaps nothing it shows changed. An override that throws does not stop
  /// the step: the error is rethrown when the step is over, and the binding
  /// reports it.
  @protected
  void rebuiltBeneath(RenderObject above) {}

  /// Whether the root element of this tree is in the element tree. False
  /// before the root mounts, after it unmounts, and between a reconcile that
  /// dropped it and its unmount.
  @protected
  bool get hasActiveRoot => _rootElement?.active ?? false;

  // Marks the children list of [element] as out of date.
  void _markChildren(RenderElement element) {
    _dirtyChildren.add(element);
    // A tree that is being taken down owes no frame.
    if (hasActiveRoot) _requestFrame?.call(forPaint: false);
  }

  // The tree has another shape: a children list changed.
  void _treeChanged() {
    _needsPaint = true;
    // Asked for each time: a paint that a failed frame left owed gets no
    // frame by itself, and is served by the next frame that is asked for.
    _requestFrame?.call(forPaint: true);
  }

  /// Whether the tree changed since it was last painted and is there to
  /// paint: false while its root element is out of the element tree, as it
  /// is between a reconcile that dropped it and its unmount.
  bool get needsPaint => _needsPaint && (_rootElement?.active ?? false);

  /// Says that [object], which is in this tree, has to be painted: it shows
  /// something else now, or it joined the tree. Called by
  /// [RenderObject.markNeedsPaint], and for an object that joins unless it
  /// comes back unchanged to a tree that has shown it as it is.
  ///
  /// The base keeps one flag for the whole tree. A renderer that paints
  /// object by object overrides it to remember which, and calls `super`. A
  /// children list that changes is not reported here: the tree is marked for
  /// paint, and the object whose list it is hears of it through
  /// [RenderObject.childrenChanged].
  @mustCallSuper
  void requestPaint(RenderObject object) {
    _needsPaint = true;
    // Asked for each time: a paint that a failed frame left owed gets no
    // frame by itself, and is served by the next frame that is asked for.
    // Inside a frame the binding looks again when the frame is over.
    _requestFrame?.call(forPaint: true);
  }

  /// Marks the children of every render object in the tree as out of date,
  /// so the next [flush] makes every list again.
  ///
  /// The binding calls it in a frame in which an error of a build was held by
  /// no element, because a reconcile then stopped part way and the list of what
  /// was rebuilt does not tell all of it. A driver
  /// calls it after it reconciled the tree outside a frame, with a direct
  /// `Element.update` of an element that is not a render element. Outside a
  /// frame the call schedules one.
  void markAllChildrenDirty() {
    _allChildrenDirty = true;
    _requestFrame?.call(forPaint: false);
  }

  /// The render step: brings the children of every render object up to date
  /// with the element tree.
  ///
  /// [rebuilt] is the list the build step returned. A reorder mounts
  /// nothing, so it is seen through that list: the render element above each
  /// element in it has its children collected again, by walking down from it
  /// and stopping at each nearest render element. So are a render element
  /// that was rebuilt, and one that a render element beneath joined or left.
  ///
  /// Every list that is owed is made even when a
  /// [RenderObject.childrenChanged] or a [rebuiltBeneath] throws. The first
  /// error is rethrown when the step is over, to the binding, which reports
  /// it to `BuildOwner.reportError` and goes on with the next renderer. A
  /// `childrenChanged` that threw is called again in the next frame that
  /// runs, and asks for none by itself.
  @mustCallSuper
  void flush(List<Element> rebuilt) {
    final rootElement = _rootElement;
    // A root that a reconcile dropped has no tree to bring up to date. What
    // is owed stays owed, for a root that a GlobalKey takes back.
    if (rootElement == null || !rootElement.active) return;
    Object? firstError;
    StackTrace? firstStackTrace;
    // Returns the render children, so that a walk goes on beneath an object
    // whose hook threw.
    List<RenderElement> update(RenderElement element) {
      final children = element._collectChildren();
      try {
        element._updateChildren(children);
      } catch (error, stackTrace) {
        firstError ??= error;
        firstStackTrace ??= stackTrace;
        // The hook is owed: the next frame that is asked for calls it again.
        _dirtyChildren.add(element);
      }
      return children;
    }

    for (final element in rebuilt) {
      // A render element marked itself when it was rebuilt.
      if (element is RenderElement || !element.active) continue;
      final above = RenderElement._nearestAbove(element);
      if (above != null && identical(above._renderObject?._owner, this)) {
        _dirtyChildren.add(above);
        try {
          rebuiltBeneath(above.renderObject);
        } catch (error, stackTrace) {
          firstError ??= error;
          firstStackTrace ??= stackTrace;
        }
      }
    }
    if (_allChildrenDirty) {
      _allChildrenDirty = false;
      _dirtyChildren.clear();
      void visit(RenderElement element) => update(element).forEach(visit);
      visit(rootElement);
    } else if (_dirtyChildren.isNotEmpty) {
      final dirty = List.of(_dirtyChildren);
      _dirtyChildren.clear();
      for (final element in dirty) {
        // One that left the tree since it was marked has no list to make.
        if (!element.active) continue;
        if (!identical(element._renderObject?._owner, this)) continue;
        update(element);
      }
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStackTrace!);
    }
  }

  /// The paint step: clears the paint that was asked for and calls
  /// [performPaint] with the root. Without a root it paints nothing.
  ///
  /// The binding calls it only when [needsPaint] is true. A renderer that
  /// overrides [needsPaint] to report work of its own gets its paint step
  /// through that.
  void paint() {
    final root = this.root;
    _needsPaint = false;
    if (root == null) return;
    performPaint(root);
  }

  /// Paints the tree beneath [root]. Called by [paint].
  ///
  /// The paint that was asked for is already cleared when it runs, so a paint
  /// asked for from inside it is owed to the next frame. An error it throws
  /// is reported to `BuildOwner.reportError`, nothing is drawn in its place,
  /// and the base does not ask for that paint again.
  @protected
  void performPaint(RenderObject root);

  /// The component that stands in this render tree in place of a subtree
  /// whose build threw.
  ///
  /// The element that holds the error calls it once for each stand-in, while
  /// the tree is being built, with the [details] it reported. The default
  /// returns an [ErrorComponent], which shows nothing. A renderer overrides
  /// it to return a component of its own vocabulary, so that a part in error
  /// can be told from an empty one.
  ///
  /// The component is dropped, and never updated, when the part builds again.
  /// It is dropped too when a `GlobalKey` moves the part under another
  /// renderer, whose owner is then asked with the same details unless the move
  /// has the part built again. So an owner may be asked for a failure that was
  /// reported before the part came to it.
  ///
  /// An error that an override throws is not held by the element that asked.
  /// It leaves that element as the error of a hook does, so the next element
  /// above that holds errors asks again, perhaps this same method. It is not
  /// called for a failure beneath a stand-in: an [ErrorComponent] stands
  /// there.
  ///
  /// It answers from the report alone. Choosing the stand-in is the one place
  /// where a render owner decides what is mounted.
  @protected
  Component buildErrorComponent(TreeErrorDetails details) =>
      ErrorComponent(details);

  void _attachRoot(
    RenderElement element,
    void Function({required bool forPaint}) requestFrame,
  ) {
    _rootElement = element;
    _requestFrame = requestFrame;
    // The frame that mounts the root paints it, and the owner is told of
    // the root as it is of every object that joins the tree.
    requestPaint(element.renderObject);
  }

  void _detachRoot() {
    _rootElement = null;
    _requestFrame = null;
    _dirtyChildren.clear();
    _needsPaint = false;
  }
}
