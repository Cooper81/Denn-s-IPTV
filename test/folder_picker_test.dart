import 'package:denns_iptv/features/downloads/download_folder.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String? of(String uri) => folderFromPicker(Uri.parse(uri));
  const android = 'content://com.android.externalstorage.documents/tree/';

  test('Die Ordnerauswahl von Android wird zum Pfad', () {
    expect(
      of('${android}primary%3ADownload%2FFilme'),
      '/storage/emulated/0/Download/Filme',
    );
    expect(of('${android}primary%3A'), '/storage/emulated/0');
    expect(of('${android}home%3AIPTV'), '/storage/emulated/0/Documents/IPTV');
    expect(of('${android}1234-ABCD%3AVideos'), '/storage/1234-ABCD/Videos');
    // Cloud-Speicher hat keinen Pfad.
    expect(of('content://com.google.android.apps.docs/tree/abc'), isNull);
  });
}
