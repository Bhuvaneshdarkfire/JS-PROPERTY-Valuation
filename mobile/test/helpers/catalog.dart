import 'dart:io';

import 'package:dpb_field/core/catalog.dart';

/// Loads the bundled catalogue for tests (main() does this from the asset bundle).
void loadTestCatalog() {
  if (!Catalog.loaded) Catalog.loadJson(File('assets/catalog/catalog.json').readAsStringSync());
}
