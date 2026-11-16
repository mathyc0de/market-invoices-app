import 'dart:convert';

import 'package:market_invoices_app/config/list_limits.dart';
import 'package:market_invoices_app/methods/database.dart';
import 'package:sqflite/sqflite.dart';

/// Marker stored in every shared list file.
const String listFileFormat = 'market_invoices_list';

/// Current version of the shared list file format.
const int listFileVersion = 1;

const String listFileMimeType = 'application/json';
const String listFileExtension = 'json';

const Set<String> _commerceTypes = {'vendas', 'precos'};

/// Error raised when a shared list file can't be read or imported.
/// [message] is user-facing (pt-BR).
class ListFileException implements Exception {
  const ListFileException(this.message);
  final String message;

  @override
  String toString() => 'ListFileException: $message';
}

class SharedCommerce {
  const SharedCommerce({
    required this.name,
    required this.type,
    this.useProductId = false,
  });

  final String name;
  final String type;
  final bool useProductId;

  Map<String, Object?> toJson() => {
        'name': name,
        'type': type,
        'useProductId': useProductId,
      };
}

class SharedProduct {
  const SharedProduct({required this.productId, required this.name});

  final int productId;
  final String name;

  Map<String, Object?> toJson() => {'productId': productId, 'name': name};
}

class SharedItem {
  const SharedItem({
    required this.name,
    required this.price,
    this.quantity = 1,
    this.type = 'kg',
    this.productId,
  });

  final String name;
  final double price;
  final double quantity;
  final String type;
  final int? productId;

  Map<String, Object?> toJson() => {
        'name': name,
        'price': price,
        'quantity': quantity,
        'type': type,
        'productId': productId,
      };
}

/// Contents of a shared list file: a single list plus the commerce data the
/// receiver needs to recreate it (commerce settings and product codes).
class ListExport {
  const ListExport({
    required this.commerce,
    required this.listName,
    required this.date,
    required this.items,
    this.products = const [],
    this.timestamp,
    this.exportedAt,
  });

  final SharedCommerce commerce;
  final List<SharedProduct> products;
  final String listName;
  final String date;
  final int? timestamp;
  final List<SharedItem> items;
  final int? exportedAt;

  /// Name shown to the user: the list name, or its date when it has none.
  String get displayName => listName.trim().isNotEmpty ? listName : date;

  Map<String, Object?> toJson() => {
        'format': listFileFormat,
        'version': listFileVersion,
        'exportedAt': exportedAt,
        'commerce': commerce.toJson(),
        'products': [for (final product in products) product.toJson()],
        'list': {
          'name': listName,
          'date': date,
          'timestamp': timestamp,
          'items': [for (final item in items) item.toJson()],
        },
      };

  String toJsonString() => const JsonEncoder.withIndent('  ').convert(toJson());

  /// Parses and validates a shared list file.
  ///
  /// Throws [ListFileException] if [source] is not a valid list file.
  factory ListExport.fromJsonString(String source) {
    // Some editors and apps prepend a UTF-8 byte order mark.
    if (source.startsWith('﻿')) source = source.substring(1);
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      throw const ListFileException(
        'O arquivo não é uma lista válida do Market Invoices.',
      );
    }
    if (decoded is! Map || decoded['format'] != listFileFormat) {
      throw const ListFileException(
        'O arquivo não é uma lista válida do Market Invoices.',
      );
    }
    final root = _JsonReader(Map<String, Object?>.from(decoded), '');

    final version = root.integer('version');
    if (version > listFileVersion) {
      throw const ListFileException(
        'Esta lista foi criada por uma versão mais nova do app. '
        'Atualize o app para importá-la.',
      );
    }
    if (version < 1) root.fail('version');

    final commerce = root.object('commerce');
    final commerceType = commerce.string('type');
    if (!_commerceTypes.contains(commerceType)) commerce.fail('type');

    final list = root.object('list');

    return ListExport(
      exportedAt: root.optionalInteger('exportedAt'),
      commerce: SharedCommerce(
        name: commerce.nonEmptyString('name').trim(),
        type: commerceType,
        useProductId: commerce.optionalBoolean('useProductId') ?? false,
      ),
      products: [
        for (final product in root.optionalObjectList('products'))
          SharedProduct(
            productId: product.integer('productId'),
            name: product.string('name'),
          ),
      ],
      listName: list.optionalString('name') ?? '',
      date: list.string('date'),
      timestamp: list.optionalInteger('timestamp'),
      items: [
        for (final item in list.objectList('items'))
          SharedItem(
            name: item.nonEmptyString('name'),
            price: item.finiteNumber('price'),
            quantity: item.optionalFiniteNumber('quantity') ?? 1,
            type: item.nonEmptyString('type'),
            productId: item.optionalInteger('productId'),
          ),
      ],
    );
  }
}

/// Typed, validating access to a decoded JSON object. Every failure becomes a
/// [ListFileException] naming the offending field.
class _JsonReader {
  _JsonReader(this._map, this._path);

  final Map<String, Object?> _map;
  final String _path;

  String _field(String key) => _path.isEmpty ? key : '$_path.$key';

  Never fail(String key) => throw ListFileException(
        'Arquivo de lista inválido ou corrompido (campo "${_field(key)}").',
      );

  bool _missing(String key) => _map[key] == null;

  String string(String key) {
    final value = _map[key];
    if (value is! String) fail(key);
    return value;
  }

  String nonEmptyString(String key) {
    final value = string(key);
    if (value.trim().isEmpty) fail(key);
    return value;
  }

  String? optionalString(String key) => _missing(key) ? null : string(key);

  int integer(String key) {
    final value = _map[key];
    if (value is int) return value;
    if (value is double && value.isFinite && value == value.roundToDouble()) {
      return value.toInt();
    }
    fail(key);
  }

  int? optionalInteger(String key) => _missing(key) ? null : integer(key);

  double finiteNumber(String key) {
    final value = _map[key];
    if (value is! num || !value.isFinite) fail(key);
    return value.toDouble();
  }

  double? optionalFiniteNumber(String key) =>
      _missing(key) ? null : finiteNumber(key);

  bool? optionalBoolean(String key) {
    if (_missing(key)) return null;
    final value = _map[key];
    if (value is! bool) fail(key);
    return value;
  }

  _JsonReader object(String key) {
    final value = _map[key];
    if (value is! Map) fail(key);
    return _JsonReader(Map<String, Object?>.from(value), _field(key));
  }

  List<_JsonReader> objectList(String key) {
    final value = _map[key];
    if (value is! List) fail(key);
    return [
      for (var i = 0; i < value.length; i++)
        if (value[i] is Map)
          _JsonReader(
            Map<String, Object?>.from(value[i] as Map),
            '${_field(key)}[$i]',
          )
        else
          fail('$key[$i]'),
    ];
  }

  List<_JsonReader> optionalObjectList(String key) =>
      _missing(key) ? const [] : objectList(key);
}

/// Builds the shareable contents of the list with [tableId].
Future<ListExport> exportList(DBManager manager, int tableId) async {
  final table = await manager.getTableById(tableId);
  if (table == null) throw const ListFileException('Lista não encontrada.');
  final commerce = await manager.getCommerceById(table.commerceId);
  if (commerce == null) {
    throw const ListFileException('Comércio da lista não encontrado.');
  }
  final items = await manager.getItems(tableId);
  final products = await manager.getProducts(commerce.id!);

  return ListExport(
    exportedAt: DateTime.now().millisecondsSinceEpoch,
    commerce: SharedCommerce(
      name: commerce.name,
      type: commerce.type,
      useProductId: commerce.useProductId,
    ),
    products: [
      for (final product in products)
        SharedProduct(productId: product.productId, name: product.name),
    ],
    listName: table.name,
    date: table.date,
    timestamp: table.timestamp,
    items: [
      for (final item in items)
        SharedItem(
          name: item.name,
          price: item.price,
          quantity: item.quantity,
          type: item.type,
          productId: item.productId,
        ),
    ],
  );
}

/// File name for a shared list, e.g. `Fruteira_DR_16-11-2026.json`.
String exportFileName(ListExport export) {
  var base = '${export.commerce.name}_${export.displayName}'
      .trim()
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]+'), '-')
      .replaceAll(RegExp(r'\s+'), '_')
      .replaceAll(RegExp(r'_{2,}'), '_')
      .replaceAll(RegExp(r'-{2,}'), '-');
  base = base.replaceAll(RegExp(r'^[._-]+|[._-]+$'), '');
  if (base.length > 60) base = base.substring(0, 60);
  if (base.isEmpty) base = 'lista';
  return '$base.$listFileExtension';
}

String _normalizeName(String name) => name.trim().toLowerCase();

/// Local commerce with the same name (ignoring case and surrounding spaces)
/// and type as the shared one, if any.
Future<Commerce?> findMatchingCommerce(
  DBManager manager,
  SharedCommerce shared,
) async {
  final target = _normalizeName(shared.name);
  for (final commerce in await manager.getCommerces()) {
    if (commerce.type == shared.type &&
        _normalizeName(commerce.name) == target) {
      return commerce;
    }
  }
  return null;
}

class ListImportResult {
  const ListImportResult({
    required this.commerce,
    required this.tableId,
    required this.createdCommerce,
    required this.importedItems,
    required this.skippedItems,
    required this.addedProducts,
  });

  /// Commerce that received the list (existing or newly created).
  final Commerce commerce;
  final int tableId;
  final bool createdCommerce;
  final int importedItems;

  /// Items beyond the list limit that were not imported.
  final int skippedItems;

  /// Product codes added to the commerce catalog.
  final int addedProducts;
}

/// Stores [data] as a new list, all in a single transaction.
///
/// The list goes into the local commerce with the same name and type, or into
/// a new commerce created with the sender's settings. Product codes the
/// receiver already has are kept untouched; only missing ones are added.
Future<ListImportResult> importList(DBManager manager, ListExport data) async {
  // Must run before the transaction: queries through `manager` inside it
  // would wait for the transaction to finish and deadlock.
  final existing = await findMatchingCommerce(manager, data.commerce);
  final limit = maxItemsForCommerceType(data.commerce.type);
  final itemsToImport = data.items.take(limit).toList();

  return manager.db.transaction((txn) async {
    final Commerce commerce;
    if (existing != null) {
      commerce = existing;
    } else {
      final newCommerce = Commerce(
        name: data.commerce.name.trim(),
        type: data.commerce.type,
        useProductId: data.commerce.useProductId,
      );
      final id = await txn.insert('commerces', newCommerce.toMap());
      commerce = Commerce(
        id: id,
        name: newCommerce.name,
        type: newCommerce.type,
        useProductId: newCommerce.useProductId,
      );
    }

    Future<int> countProducts() async {
      final rows = await txn.rawQuery(
        'SELECT COUNT(*) AS total FROM products WHERE commerce_id = ?',
        [commerce.id],
      );
      return rows.first['total'] as int;
    }

    final productsBefore = await countProducts();
    for (final product in data.products) {
      await txn.insert(
        'products',
        Product(
          commerceId: commerce.id!,
          productId: product.productId,
          name: product.name,
        ).toMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    final addedProducts = await countProducts() - productsBefore;

    final tableId = await txn.insert(
      'tables',
      Tables(
        commerceId: commerce.id!,
        name: data.listName,
        date: data.date,
        timestamp: data.timestamp,
      ).toMap(),
    );

    for (final item in itemsToImport) {
      await txn.insert(
        'items',
        Item(
          tableId: tableId,
          name: item.name,
          price: item.price,
          quantity: item.quantity,
          type: item.type,
          productId: item.productId,
        ).toMap(),
      );
    }

    return ListImportResult(
      commerce: commerce,
      tableId: tableId,
      createdCommerce: existing == null,
      importedItems: itemsToImport.length,
      skippedItems: data.items.length - itemsToImport.length,
      addedProducts: addedProducts,
    );
  });
}
