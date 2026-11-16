import 'package:intl/intl.dart' show NumberFormat;
import 'package:sqflite/sqflite.dart';

late final DBManager db;


class Commerce {
  const Commerce ({
    this.id,
    required this.name,
    required this.type,
    this.useProductId = false,
  });

  final int? id;
  final String name;
  final String type;
  final bool useProductId;

   Map<String, Object?> toMap() {
    return {
      'name': name,
      'type': type,
      'use_product_id': useProductId ? 1 : 0,
    };
  }
}


class Product {
  const Product({
    this.id,
    required this.commerceId,
    required this.productId,
    required this.name,
  });

  final int? id;
  final int commerceId;
  final int productId;
  final String name;

  Map<String, Object?> toMap() {
    return {
      'commerce_id': commerceId,
      'product_id': productId,
      'name': name,
    };
  }

  @override
  String toString() {
    return """
    product(
    id: $id,
    commerce_id: $commerceId,
    product_id: $productId,
    name: $name,
    )""";
  }
}



class Item {
  const Item(
    {
      this.id, 
      required this.tableId,
      required this.name, 
      required this.price, 
      this.quantity = 1,
      this.type = "kg",
      this.productId,
    });

  final int? id;
  final int tableId;
  final String name;
  final double price;
  final double quantity;
  final String type;
  final int? productId;

  Map<String, Object?> toMap() {
    return {
      'table_id': tableId,
      'name': name,
      'price': price,
      'quantity': quantity,
      'type': type,
      'product_id': productId,
    };
  }

  String representation() {
    final NumberFormat f = NumberFormat.currency(symbol: "R\$");
    return "$name ${f.format(price)}";
    }
  
  String extract() {
    return "$name $price";
  }


  @override
  String toString() {
    return """
    item(
    table_id: $tableId,
    name: $name, 
    price: $price, 
    quantity: $quantity,
    type: $type
    item_id: $id,
    product_id: $productId,
    )""";
  }
}

class Tables {

  Tables({
    this.id, 
    required this.commerceId,
    required this.name, 
    required this.date,
    this.timestamp,
    });

  final int? id;
  final int commerceId;
  final String name;
  final String date;
  final int? timestamp;
  

  Map<String, Object?> toMap() {
    return {
      'commerce_id': commerceId,
      'name': name,
      'date': date,
      'timestamp': timestamp ?? DateTime.now().millisecondsSinceEpoch,
    };
  }

  @override
  String toString() {
    return """
      tables{
        table_id: $id, 
        commerce_id: $commerceId
        name: $name, 
        date: $date,
        timestamp: $timestamp,
        }""";
  }

}


class DBManager {
  const DBManager({required this.db});
  final Database db;

  // Future<String> getRawData() async {
  //   var tables = await db.query("tables");
  //   var items = await db.query("items");
  //   return tables.toString() + items.toString();
  // }

  Future<void> insertCommerce(Commerce commerce) async {
    await db.insert(
      "commerces", 
      commerce.toMap());
    return;
  }

  Future<void> removeCommerce(int commerceid) async {
    await db.delete("commerces", where: 'commerce_id=$commerceid');
  }

  Future<void> updateCommerce(int commerceid, String newName, bool useProductId) async {
    await db.rawUpdate(
      """
      UPDATE commerces SET name = ?, use_product_id = ? WHERE commerce_id = $commerceid
      """, [newName, useProductId ? 1 : 0]
    );
  }

  Future<void> insertProduct(Product product) async {
    await db.insert(
      "products",
      product.toMap(),
      conflictAlgorithm: ConflictAlgorithm.abort
    );
  }

  Future<void> removeProduct(int productId, int commerceId) async {
    await db.delete(
      "products",
      where: 'product_id = $productId AND commerce_id = $commerceId'
    );
  }

  Future<List<Product>> getProducts(int commerceId) async {
    final List<Map<String, Object?>> products = await db.query(
      "products",
      where: "commerce_id = $commerceId",
      orderBy: "product_id ASC"
    );
    if (products.isEmpty) return [];
    return [
      for (
        final {
        'id': id as int,
        'commerce_id': commerceId as int,
        'product_id': productId as int,
        'name': name as String
        } in products)
      Product(
        id: id,
        commerceId: commerceId,
        productId: productId,
        name: name
      )
    ];
  }
 
  Future<void> insertTable(Tables table) async {
    await db.insert(
      "tables", 
      table.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace
    );
  }

  Future<void> removeTable(Tables table) async {
    await db.delete(
      "tables",
      where: 'table_id = ${table.id}'
    );
   }


  Future<void> insertItem(Item item) async {
    await db.insert(
      "items", 
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.abort);
    return;
  }


  Future<void> removeItem(Item item) async {
    await db.delete(
      "items",
      where: "item_id = ${item.id}"
    );
    return;
  }

  Future<List<Commerce>> getCommerces() async {
    final List<Map<String, Object?>> commerces = await db.query("commerces");
    if (commerces.isEmpty) return [];
    return [
      for (
        final {
        'commerce_id': id as int,
        'name': name as String,
        'type': type as String,
        'use_product_id': useProductId as int
      } in commerces)
      Commerce(id: id, name: name, type: type, useProductId: useProductId == 1)
    ];
  }


  Future<Commerce?> getCommerceById(int commerceId) async {
    final rows = await db.query(
      "commerces",
      where: "commerce_id = ?",
      whereArgs: [commerceId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return Commerce(
      id: row['commerce_id'] as int,
      name: row['name'] as String,
      type: row['type'] as String,
      useProductId: (row['use_product_id'] as int?) == 1,
    );
  }

  Future<Tables?> getTableById(int tableId) async {
    final rows = await db.query(
      "tables",
      where: "table_id = ?",
      whereArgs: [tableId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return Tables(
      id: row['table_id'] as int,
      commerceId: row['commerce_id'] as int,
      name: row['name'] as String,
      date: row['date'] as String,
      timestamp: row['timestamp'] as int?,
    );
  }

  Future<List<Tables>> getTables(int commerceId) async {
    final List<Map<String, Object?>> tables = await db.query("tables", where: "commerce_id = $commerceId", orderBy: "table_id ASC");
    if (tables.isEmpty) return [];
    return [
      for (
        final {
        'table_id': id as int,
        'name': name as String,
        'date': date as String,
        'commerce_id': commerceId as int,
        'timestamp': timestamp as int?
        }
      in tables)
      Tables(name: name, id: id, date: date, commerceId: commerceId, timestamp: timestamp)
    ].reversed.toList();
  }

  Future<double> getTotal(int tableId) async {
    double sum = 0;
    final List<Map<String, Object?>> items = await db.query(
      'items',
      where: 'table_id = $tableId',
      columns: ['price', 'quantity']
    );
    for (final {
      'price': price as double,
      'quantity': quantity as double
    } in items) {
        sum += price * quantity;
      }
    return sum;
  }


  Future<List<Item>> getItems(int tableId) async {
    final List<Map<String, Object?>> items = await db.query(
      'items',
      where: 'table_id = $tableId',
      orderBy: 'name ASC'
    );
    return [
      for (
        final {
        'item_id': id as int,
        'name': name as String,
        'price': price as double,
        'table_id': tableId as int,
        'quantity': quantity as double,
        'type': type as String,
        'product_id': productId as int?,
        }
      in items)
      Item(
        id: id ,
        name: name, 
        tableId: tableId, 
        price: price, 
        quantity: quantity, 
        type: type,
        productId: productId,
        )
    ];
  }

  Future<void> updateItem(Item item) async {
    await db.rawUpdate(
      """
        UPDATE items SET name = ?, price = ?, quantity = ?, type = ?, product_id = ? WHERE item_id = ${item.id}
      """,
      [item.name, item.price, item.quantity, item.type, item.productId]
    );
  }

  Future<void> updateTable(Tables table) async {
    await db.rawUpdate(
      """
        UPDATE tables SET name = ? WHERE table_id = ${table.id}
      """,
      [table.name]
    );
  }

  /// Busca o preço de um produto na última tabela anterior que contém esse produto
  Future<double?> getPreviousPrice(int commerceId, int productId, int currentTimestamp) async {
    final result = await db.rawQuery(
      """
      SELECT i.price 
      FROM items i
      INNER JOIN tables t ON i.table_id = t.table_id
      WHERE t.commerce_id = ?
        AND i.product_id = ?
        AND t.timestamp < ?
      ORDER BY t.timestamp DESC
      LIMIT 1
      """,
      [commerceId, productId, currentTimestamp]
    );
    
    if (result.isEmpty) return null;
    return result.first['price'] as double?;
  }

  // Future<void> logData() async {
  //   print(await getRawData());
  // }

}