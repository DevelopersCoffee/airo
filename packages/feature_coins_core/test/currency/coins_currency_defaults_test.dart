import 'package:feature_coins_core/src/currency/coins_currency_defaults.dart';
import 'package:feature_coins_core/src/models/currency.dart';
import 'package:test/test.dart';

void main() {
  group('CoinsCurrencyDefaults', () {
    test('user selection wins over locale and timezone', () {
      expect(
        CoinsCurrencyDefaults.resolve(
          userSelectedCode: 'EUR',
          platformLocale: 'en_US',
          timeZoneName: 'America/New_York',
        ),
        'EUR',
      );
    });

    test('prefers locale region when user has not chosen', () {
      expect(
        CoinsCurrencyDefaults.resolve(
          userSelectedCode: null,
          platformLocale: 'en_GB',
          timeZoneName: 'UTC',
        ),
        CurrencyCode.gbp.code,
      );
    });

    test('a recognised time zone outranks the en_US factory locale', () {
      String resolve(String zone, Duration offset) =>
          CoinsCurrencyDefaults.resolve(
            platformLocale: 'en_US',
            timeZoneName: zone,
            timeZoneOffset: offset,
          );

      const india = Duration(hours: 5, minutes: 30);
      expect(resolve('IST', india), 'INR');
      expect(resolve('Asia/Kolkata', india), 'INR');
      expect(resolve('PST', const Duration(hours: -8)), 'USD');
      // Israel Standard Time shares the abbreviation.
      expect(resolve('IST', const Duration(hours: 2)), 'USD');
    });

    test('a chosen region still wins over the time zone', () {
      expect(
        CoinsCurrencyDefaults.resolve(
          platformLocale: 'en_GB',
          timeZoneName: 'IST',
          timeZoneOffset: const Duration(hours: 5, minutes: 30),
        ),
        'GBP',
      );
    });

    test('falls back to timezone when locale is ambiguous', () {
      expect(
        CoinsCurrencyDefaults.resolve(
          userSelectedCode: null,
          platformLocale: 'en',
          timeZoneName: 'Asia/Kolkata',
        ),
        CurrencyCode.inr.code,
      );
    });

    test('defaults to INR when locale and timezone are unusable', () {
      expect(
        CoinsCurrencyDefaults.resolve(
          userSelectedCode: null,
          platformLocale: '',
          timeZoneName: '',
        ),
        CurrencyCode.inr.code,
      );
    });
  });
}
