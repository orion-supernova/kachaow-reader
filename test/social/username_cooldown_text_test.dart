import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kachaow_reader/features/social/convex_client.dart';
import 'package:kachaow_reader/features/social/social_widgets.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';

void main() {
  test('the username cooldown names the next allowed date', () async {
    await initializeDateFormatting();
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    final tr = await AppLocalizations.delegate.load(const Locale('tr'));
    final at = DateTime(2027, 1, 10, 12).millisecondsSinceEpoch;
    final e = ConvexException(
      ConvexErrorKind.app,
      'x',
      code: 'username_cooldown',
      data: {'code': 'username_cooldown', 'retryAt': at},
    );
    expect(
      socialErrorText(en, e),
      'You can change your username again on Jan 10, 2027.',
    );
    expect(socialErrorText(tr, e), contains('10 Oca 2027'));
    expect(
      socialErrorText(
        en,
        const ConvexException(
          ConvexErrorKind.app,
          'x',
          code: 'username_cooldown',
        ),
      ),
      en.socialErrCooldown,
    );
  });
}
