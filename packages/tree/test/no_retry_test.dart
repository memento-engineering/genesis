// Nothing in the engine builds an element again because its build failed. The
// names of what once did stay out of the library.
import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('nothing that retried a build or healed a parent is left in lib', () {
    const names = [
      '_retries',
      'retryFailedBuild',
      '_fileRetries',
      '_retryFailedAncestors',
      '_failedAbove',
      '_topFailedFrom',
      '_passThrew',
      '_healing',
      '_healDepth',
      'byHeal',
      '_changedSinceSettle',
    ];
    final files = [
      for (final entity in Directory('lib').listSync(recursive: true))
        if (entity is File && entity.path.endsWith('.dart')) entity,
    ];
    expect(files, isNotEmpty);
    expect([
      for (final file in files)
        for (final name in names)
          if (file.readAsStringSync().contains(name)) '${file.path}: $name',
    ], isEmpty);
  });
}
