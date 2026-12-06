import 'package:doodhdiary/features/management/models/catalog_models.dart';
import 'package:doodhdiary/features/management/services/catalog_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CatalogService.productIdFor', () {
    test('makes a lowercase id the rules accept', () {
      final pattern = RegExp(r'^[a-z0-9_]{2,40}$');

      for (final (name, id) in [
        ('Buffalo Milk', 'buffalo_milk'),
        ('  Paneer  ', 'paneer'),
        ('A2 Cow-Milk (500ml)', 'a2_cow_milk_500ml'),
        ('Ghee!!', 'ghee'),
      ]) {
        final result = CatalogService.productIdFor(name);
        expect(result, id);
        expect(pattern.hasMatch(result), isTrue, reason: result);
      }
    });

    test('caps the id at 40 characters', () {
      expect(CatalogService.productIdFor('x' * 80).length, 40);
    });

    test('names with no letters or digits give an empty id', () {
      expect(CatalogService.productIdFor('!!!'), '');
    });
  });

  test('rateId matches the rate history document format', () {
    expect(CatalogService.rateId('cow', '2026-12-05'), 'cow_20261205');
  });

  group('CatalogService.nextMilkmanId', () {
    test('continues the milkman_N sequence', () {
      expect(
        CatalogService.nextMilkmanId(['milkman_1', 'milkman_3', 'milkman_2']),
        'milkman_4',
      );
    });

    test('ignores ids that are not in the sequence', () {
      expect(
        CatalogService.nextMilkmanId(['ravi', 'milkman_x', 'milkman_9']),
        'milkman_10',
      );
      expect(CatalogService.nextMilkmanId([]), 'milkman_1');
    });
  });

  group('validation', () {
    test('names', () {
      expect(CatalogService.validateName('Cow Milk'), isNull);
      expect(CatalogService.validateName(' a '), isNotNull);
      expect(CatalogService.validateName('x' * 61), isNotNull);
    });

    test('phones are optional but must be valid mobiles', () {
      expect(CatalogService.validatePhone(''), isNull);
      expect(CatalogService.validatePhone('9876543210'), isNull);
      expect(CatalogService.validatePhone('1234567890'), isNotNull);
      expect(CatalogService.validatePhone('98765'), isNotNull);
    });

    test('rates', () {
      expect(CatalogService.validateRate(6000), isNull);
      expect(CatalogService.validateRate(100000), isNull);
      expect(CatalogService.validateRate(null), isNotNull);
      expect(CatalogService.validateRate(0), isNotNull);
      expect(CatalogService.validateRate(100001), isNotNull);
    });
  });

  group('ProductModel', () {
    test('reads units and status', () {
      final paneer = ProductModel.fromMap('paneer', {
        'name': 'Paneer',
        'unit': 'kg',
        'ratePaise': 32000,
      });
      final cow = ProductModel.fromMap('cow', {
        'name': 'Cow Milk',
        'unit': 'litre',
        'ratePaise': 6000,
        'status': 'inactive',
      });

      expect(paneer.unitLabel, 'kg');
      expect(paneer.isActive, isTrue);
      expect(cow.unitLabel, 'L');
      expect(cow.isActive, isFalse);
    });
  });
}
