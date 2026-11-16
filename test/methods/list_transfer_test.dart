import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:market_invoices_app/config/list_limits.dart';
import 'package:market_invoices_app/methods/database.dart';
import 'package:market_invoices_app/methods/list_transfer.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/test_database.dart';

/// Creates a commerce with one list and returns (commerceId, tableId).
Future<(int, int)> seedList(
  DBManager manager, {
  String name = 'Fruteira DR',
  String type = 'vendas',
  bool useProductId = true,
  String listName = 'Manhã',
  String date = '16/11/2026',
  int timestamp = 1763300000000,
  List<Item> Function(int tableId)? items,
  List<Product> Function(int commerceId)? products,
}) async {
  await manager.insertCommerce(
    Commerce(name: name, type: type, useProductId: useProductId),
  );
  final commerce = (await manager.getCommerces()).last;
  for (final product in products?.call(commerce.id!) ?? <Product>[]) {
    await manager.insertProduct(product);
  }
  await manager.insertTable(Tables(
    commerceId: commerce.id!,
    name: listName,
    date: date,
    timestamp: timestamp,
  ));
  final table = (await manager.getTables(commerce.id!)).first;
  for (final item in items?.call(table.id!) ?? <Item>[]) {
    await manager.insertItem(item);
  }
  return (commerce.id!, table.id!);
}

ListExport sampleExport({
  String commerceName = 'Fruteira DR',
  String type = 'vendas',
  List<SharedProduct> products = const [],
  List<SharedItem>? items,
}) {
  return ListExport(
    commerce: SharedCommerce(name: commerceName, type: type, useProductId: true),
    products: products,
    listName: 'Tarde',
    date: '15/11/2026',
    timestamp: 1763200000000,
    items: items ??
        const [
          SharedItem(name: 'Banana', price: 5.5, quantity: 2, type: 'kg', productId: 12),
          SharedItem(name: 'Abacaxi', price: 8, quantity: 3, type: 'un'),
        ],
  );
}

Map<String, Object?> validFileJson() =>
    jsonDecode(sampleExport().toJsonString()) as Map<String, Object?>;

void main() {
  late DBManager manager;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    manager = await createTestDatabase();
  });

  tearDown(() async {
    await manager.db.close();
  });

  group('DB lookups', () {
    test('getCommerceById and getTableById return stored rows', () async {
      final (commerceId, tableId) = await seedList(manager);

      final commerce = await manager.getCommerceById(commerceId);
      final table = await manager.getTableById(tableId);

      expect(commerce?.name, 'Fruteira DR');
      expect(commerce?.useProductId, isTrue);
      expect(table?.name, 'Manhã');
      expect(table?.timestamp, 1763300000000);
      expect(await manager.getCommerceById(999), isNull);
      expect(await manager.getTableById(999), isNull);
    });
  });

  group('export', () {
    test('round-trips every field through the file format', () async {
      final (commerceId, tableId) = await seedList(
        manager,
        products: (commerceId) => [
          Product(commerceId: commerceId, productId: 12, name: 'Banana'),
          Product(commerceId: commerceId, productId: 30, name: 'Maçã'),
        ],
        items: (tableId) => [
          Item(tableId: tableId, name: 'Banana', price: 5.5, quantity: 1.25, type: 'kg', productId: 12),
          Item(tableId: tableId, name: 'Abacaxi', price: 8, quantity: 3, type: 'un'),
        ],
      );
      expect(commerceId, isPositive);

      final export = await exportList(manager, tableId);
      final parsed = ListExport.fromJsonString(export.toJsonString());

      expect(parsed.commerce.name, 'Fruteira DR');
      expect(parsed.commerce.type, 'vendas');
      expect(parsed.commerce.useProductId, isTrue);
      expect(parsed.listName, 'Manhã');
      expect(parsed.date, '16/11/2026');
      expect(parsed.timestamp, 1763300000000);
      expect(parsed.exportedAt, isNotNull);
      expect(
        parsed.products.map((p) => (p.productId, p.name)),
        [(12, 'Banana'), (30, 'Maçã')],
      );
      expect(
        parsed.items.map((i) => (i.name, i.price, i.quantity, i.type, i.productId)),
        [
          ('Abacaxi', 8.0, 3.0, 'un', null),
          ('Banana', 5.5, 1.25, 'kg', 12),
        ],
      );
    });

    test('throws when the list does not exist', () async {
      expect(
        () => exportList(manager, 42),
        throwsA(isA<ListFileException>()),
      );
    });

    test('builds a safe file name', () {
      const named = ListExport(
        commerce: SharedCommerce(name: 'Fruteira  DR/Centro', type: 'vendas'),
        listName: '',
        date: '16/11/2026',
        items: [],
      );
      expect(exportFileName(named), 'Fruteira_DR-Centro_16-11-2026.json');

      const withListName = ListExport(
        commerce: SharedCommerce(name: 'Promoções', type: 'precos'),
        listName: 'Semana 1',
        date: '16/11/2026',
        items: [],
      );
      expect(exportFileName(withListName), 'Promoções_Semana_1.json');
    });
  });

  group('import', () {
    test('creates commerce, product codes, list and items in an empty DB', () async {
      final result = await importList(
        manager,
        sampleExport(products: const [SharedProduct(productId: 12, name: 'Banana')]),
      );

      expect(result.createdCommerce, isTrue);
      expect(result.importedItems, 2);
      expect(result.skippedItems, 0);
      expect(result.addedProducts, 1);

      final commerces = await manager.getCommerces();
      expect(commerces, hasLength(1));
      expect(commerces.single.name, 'Fruteira DR');
      expect(commerces.single.type, 'vendas');
      expect(commerces.single.useProductId, isTrue);
      expect(result.commerce.id, commerces.single.id);

      final table = await manager.getTableById(result.tableId);
      expect(table?.name, 'Tarde');
      expect(table?.date, '15/11/2026');
      expect(table?.timestamp, 1763200000000);

      final items = await manager.getItems(result.tableId);
      expect(
        items.map((i) => (i.name, i.price, i.quantity, i.type, i.productId)),
        [
          ('Abacaxi', 8.0, 3.0, 'un', null),
          ('Banana', 5.5, 2.0, 'kg', 12),
        ],
      );

      final products = await manager.getProducts(commerces.single.id!);
      expect(products.single.name, 'Banana');
    });

    test('adds the list to a commerce with the same name ignoring case and spaces', () async {
      final (commerceId, _) = await seedList(manager, useProductId: false);

      final result = await importList(
        manager,
        sampleExport(commerceName: '  fruteira dr '),
      );

      expect(result.createdCommerce, isFalse);
      expect(result.commerce.id, commerceId);
      expect(await manager.getCommerces(), hasLength(1));
      expect(await manager.getTables(commerceId), hasLength(2));
      // The receiver's settings are left untouched.
      expect((await manager.getCommerceById(commerceId))?.useProductId, isFalse);
    });

    test('creates a new commerce when the type differs', () async {
      await seedList(manager, type: 'precos', useProductId: false);

      final result = await importList(manager, sampleExport(type: 'vendas'));

      expect(result.createdCommerce, isTrue);
      final commerces = await manager.getCommerces();
      expect(commerces.map((c) => c.type), unorderedEquals(['precos', 'vendas']));
    });

    test('keeps local product names and only adds missing codes', () async {
      final (commerceId, _) = await seedList(
        manager,
        products: (commerceId) => [
          Product(commerceId: commerceId, productId: 12, name: 'Banana prata'),
        ],
      );

      final result = await importList(
        manager,
        sampleExport(products: const [
          SharedProduct(productId: 12, name: 'Banana nanica'),
          SharedProduct(productId: 40, name: 'Laranja'),
        ]),
      );

      expect(result.addedProducts, 1);
      final products = await manager.getProducts(commerceId);
      expect(
        products.map((p) => (p.productId, p.name)),
        [(12, 'Banana prata'), (40, 'Laranja')],
      );
    });

    test('truncates items above the list limit', () async {
      final items = [
        for (var i = 0; i < maxSellListItems + 3; i++)
          SharedItem(name: 'Produto $i', price: 1, quantity: 1, type: 'un'),
      ];

      final result = await importList(manager, sampleExport(items: items));

      expect(result.importedItems, maxSellListItems);
      expect(result.skippedItems, 3);
      expect(await manager.getItems(result.tableId), hasLength(maxSellListItems));
    });

    test('importing the same file twice creates two lists', () async {
      final data = sampleExport();
      final first = await importList(manager, data);
      final second = await importList(manager, data);

      expect(second.commerce.id, first.commerce.id);
      expect(second.tableId, isNot(first.tableId));
      expect(await manager.getTables(first.commerce.id!), hasLength(2));
    });
  });

  group('file validation', () {
    void expectInvalid(String source) {
      expect(
        () => ListExport.fromJsonString(source),
        throwsA(isA<ListFileException>()),
      );
    }

    String withChange(void Function(Map<String, Object?> json) change) {
      final json = validFileJson();
      change(json);
      return jsonEncode(json);
    }

    Map<String, Object?> listOf(Map<String, Object?> json) =>
        json['list'] as Map<String, Object?>;

    test('accepts a valid file, with or without a byte order mark', () {
      final source = sampleExport().toJsonString();
      expect(ListExport.fromJsonString(source).items, hasLength(2));
      expect(ListExport.fromJsonString('﻿$source').items, hasLength(2));
    });

    test('rejects text that is not JSON', () => expectInvalid('not json'));

    test('rejects JSON from another app', () {
      expectInvalid('{"hello": "world"}');
      expectInvalid('[1, 2, 3]');
      expectInvalid(withChange((json) => json['format'] = 'other'));
    });

    test('rejects files from a newer version with a specific message', () {
      expect(
        () => ListExport.fromJsonString(withChange((json) => json['version'] = 2)),
        throwsA(isA<ListFileException>().having(
          (e) => e.message,
          'message',
          contains('versão mais nova'),
        )),
      );
    });

    test('rejects an unknown commerce type', () {
      expectInvalid(withChange((json) {
        (json['commerce'] as Map<String, Object?>)['type'] = 'outro';
      }));
    });

    test('rejects a missing commerce name', () {
      expectInvalid(withChange((json) {
        (json['commerce'] as Map<String, Object?>)['name'] = '  ';
      }));
    });

    test('rejects malformed items', () {
      expectInvalid(withChange((json) {
        ((listOf(json)['items'] as List).first as Map)['price'] = 'caro';
      }));
      expectInvalid(withChange((json) {
        ((listOf(json)['items'] as List).first as Map)['type'] = '';
      }));
      expectInvalid(withChange((json) {
        ((listOf(json)['items'] as List).first as Map).remove('name');
      }));
      expectInvalid(withChange((json) => listOf(json)['items'] = 'nada'));
    });

    test('keeps unusual item types written by the sender', () {
      final source = withChange((json) {
        ((listOf(json)['items'] as List).first as Map)['type'] = 'cx';
      });
      expect(ListExport.fromJsonString(source).items.first.type, 'cx');
    });
  });
}
