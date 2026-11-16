import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:market_invoices_app/config/list_limits.dart';
import 'package:market_invoices_app/methods/database.dart' show Commerce;
import 'package:market_invoices_app/methods/list_transfer.dart';
import 'package:market_invoices_app/widgets/list_transfer_ui.dart';

ListExport export({int itemCount = 2, List<SharedProduct> products = const []}) {
  return ListExport(
    commerce: const SharedCommerce(name: 'Fruteira DR', type: 'vendas'),
    listName: 'Tarde',
    date: '15/11/2026',
    products: products,
    items: [
      for (var i = 0; i < itemCount; i++)
        SharedItem(name: 'Produto $i', price: 1, type: 'un'),
    ],
  );
}

/// Opens the dialog and returns a getter for its result once closed.
Future<bool? Function()> openDialog(
  WidgetTester tester,
  ListExport data, {
  Commerce? existing,
}) async {
  bool? result;
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          result = await showDialog<bool>(
            context: context,
            builder: (_) => ImportListDialog(data: data, existingCommerce: existing),
          );
        },
        child: const Text('open'),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return () => result;
}

void main() {
  testWidgets('previews a list for a new commerce and confirms', (tester) async {
    final result = await openDialog(
      tester,
      export(products: const [SharedProduct(productId: 1, name: 'A')]),
    );

    expect(find.text('Fruteira DR'), findsOneWidget);
    expect(find.text('Vendas'), findsOneWidget);
    expect(find.text('Tarde · 15/11/2026'), findsOneWidget);
    expect(find.text('2 produtos · 1 código de produto'), findsOneWidget);
    expect(find.text('O comércio "Fruteira DR" será criado.'), findsOneWidget);

    await tester.tap(find.text('Importar'));
    await tester.pumpAndSettle();
    expect(result(), isTrue);
  });

  testWidgets('mentions the existing commerce and warns about the limit', (tester) async {
    await openDialog(
      tester,
      export(itemCount: maxSellListItems + 1),
      existing: const Commerce(id: 7, name: 'fruteira dr', type: 'vendas'),
    );

    expect(
      find.text('A lista será adicionada ao comércio "fruteira dr".'),
      findsOneWidget,
    );
    expect(find.textContaining('primeiros $maxSellListItems produtos'), findsOneWidget);
  });

  testWidgets('cancel returns false', (tester) async {
    final result = await openDialog(tester, export());
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.byType(ImportListDialog), findsNothing);
    expect(result(), isFalse);
  });

  test('importSummary reports skipped items', () {
    const commerce = Commerce(id: 1, name: 'Fruteira DR', type: 'vendas');
    expect(
      importSummary(const ListImportResult(
        commerce: commerce,
        tableId: 1,
        createdCommerce: false,
        importedItems: 1,
        skippedItems: 0,
        addedProducts: 0,
      )),
      'Lista importada em "Fruteira DR": 1 produto importado',
    );
    expect(
      importSummary(const ListImportResult(
        commerce: commerce,
        tableId: 1,
        createdCommerce: true,
        importedItems: 57,
        skippedItems: 3,
        addedProducts: 0,
      )),
      'Lista importada em "Fruteira DR": 57 produtos importados '
      '(3 acima do limite ficaram de fora)',
    );
  });
}
