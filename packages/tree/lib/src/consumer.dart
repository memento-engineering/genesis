import 'build_context.dart';
import 'component.dart';
import 'provider.dart';
import 'single_child.dart';

/// Takes the nearest value of [T] and hands it to [builder].
///
/// It gives a component the value of a provider that the same build mounts.
/// The context of that build stands above the provider and does not see it.
/// The context of a `Consumer` beneath the provider does:
///
/// ```dart
/// @override
/// Component build(BuildContext context) => Provider<Settings>(
///   create: (context) => Settings(),
///   child: Consumer<Settings>(
///     builder: (context, settings, child) => Title(settings.name),
///   ),
/// );
/// ```
///
/// **It depends on the whole value.** The [builder] is called again
/// on every change of the value, whichever part of it the builder reads.
///
/// **What does not need the value goes in [child].** The builder receives it
/// and places it where it belongs. It is the same instance on each call, so a
/// changed value does not build it again.
///
/// **A value that may be absent.** What happens with no value follows the
/// type argument, as for [ProviderBuildContext.watch]: `Consumer<Settings>`
/// throws a [StateError] and `Consumer<Settings?>` hands null to the builder.
///
/// It may stand alone or as a link of a [Nest] or a [MultiProvider]. As a
/// link it receives the rest of the chain as its child.
final class Consumer<T> extends SingleChildStatelessComponent {
  /// Creates a component that builds with the nearest value of [T].
  ///
  /// Leave [child] null when the builder needs none, or when an enclosing
  /// [Nest] supplies it.
  const Consumer({required this.builder, super.child, super.key});

  /// Describes the subtree for the value.
  ///
  /// Its `context` is the one of this `Consumer`. Its `child` is the rest of
  /// the chain when this is a link of a [Nest], and [Consumer.child]
  /// otherwise, which is null when none was given.
  final Component Function(BuildContext context, T value, Component? child)
  builder;

  @override
  Component build(BuildContext context) => buildWithChild(context, child);

  @override
  Component buildWithChild(BuildContext context, Component? child) =>
      builder(context, Provider.of<T>(context), child);
}
