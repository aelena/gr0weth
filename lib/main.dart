import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'data/settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(_fontLicences);
  final own = await getApplicationSupportDirectory();
  runApp(
    WritingApp(
      settings: await Settings.load(own.path),
      quotes: p.join(own.path, 'quotes'),
      bookIndex: p.join(own.path, 'books.sqlite'),
    ),
  );
}

/// The Open Font License requires its text to travel with the fonts.
Stream<LicenseEntry> _fontLicences() async* {
  const fonts = {
    'Cormorant Garamond': 'cormorant_garamond',
    'EB Garamond': 'eb_garamond',
    'IBM Plex Mono': 'ibm_plex_mono',
  };
  for (final MapEntry(key: name, value: folder) in fonts.entries) {
    final text = await rootBundle.loadString('assets/fonts/$folder/OFL.txt');
    yield LicenseEntryWithLineBreaks([name], text);
  }
}
