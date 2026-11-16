import 'dart:convert' show utf8;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:market_invoices_app/config/list_limits.dart';
import 'package:market_invoices_app/methods/database.dart' show Commerce, db;
import 'package:market_invoices_app/methods/list_transfer.dart';
import 'package:market_invoices_app/widgets/dialogs.dart' show ErrorDialog;
import 'package:share_plus/share_plus.dart';

/// Same cap MainActivity.kt applies to files received from other apps.
const int _maxListFileBytes = 2 * 1024 * 1024;

/// Exports the list with [tableId] to a file and opens the share sheet.
Future<void> shareListFile(int tableId, ScaffoldMessengerState messenger) async {
  try {
    final export = await exportList(db, tableId);
    if (export.items.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Nenhum produto para compartilhar')),
      );
      return;
    }
    final fileName = exportFileName(export);
    await SharePlus.instance.share(ShareParams(
      title: 'Compartilhar lista',
      subject: '${export.commerce.name} · ${export.displayName}',
      files: [
        XFile.fromData(
          utf8.encode(export.toJsonString()),
          mimeType: listFileMimeType,
          name: fileName,
        ),
      ],
      fileNameOverrides: [fileName],
    ));
  } on ListFileException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  } catch (e) {
    debugPrint('Erro ao compartilhar lista: $e');
    messenger.showSnackBar(
      const SnackBar(content: Text('Não foi possível compartilhar a lista')),
    );
  }
}

Future<void> showListImportError(BuildContext context, String message) {
  return showDialog(
    context: context,
    builder: (context) => ErrorDialog(errorMessage: message),
  );
}

/// Lets the user pick a shared list file and imports it after confirmation.
/// Returns `null` if nothing was imported.
Future<ListImportResult?> pickAndImportListFile(BuildContext context) async {
  final PlatformFile? file;
  try {
    file = await FilePicker.pickFile(
      dialogTitle: 'Selecione a lista compartilhada',
    );
  } catch (e) {
    debugPrint('Erro ao abrir seletor de arquivos: $e');
    if (context.mounted) {
      await showListImportError(
        context,
        'Não foi possível abrir o seletor de arquivos.',
      );
    }
    return null;
  }
  if (file == null || !context.mounted) return null;

  final String content;
  try {
    final length = await file.length();
    if (length != null && length > _maxListFileBytes) {
      throw const ListFileException(
        'O arquivo é grande demais para ser uma lista do Market Invoices.',
      );
    }
    content = utf8.decode(await file.readAsBytes());
  } on ListFileException catch (e) {
    if (context.mounted) await showListImportError(context, e.message);
    return null;
  } on FormatException {
    if (context.mounted) {
      await showListImportError(
        context,
        'O arquivo não é uma lista válida do Market Invoices.',
      );
    }
    return null;
  } catch (e) {
    debugPrint('Erro ao ler arquivo: $e');
    if (context.mounted) {
      await showListImportError(context, 'Não foi possível ler o arquivo.');
    }
    return null;
  }

  if (!context.mounted) return null;
  return importListFromContent(context, content);
}

/// Validates [content], asks the user to confirm and imports the list.
/// Returns `null` if the file is invalid or the user cancels.
Future<ListImportResult?> importListFromContent(
  BuildContext context,
  String content,
) async {
  final ListExport data;
  try {
    data = ListExport.fromJsonString(content);
  } on ListFileException catch (e) {
    await showListImportError(context, e.message);
    return null;
  }

  final existing = await findMatchingCommerce(db, data.commerce);
  if (!context.mounted) return null;

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => ImportListDialog(
      data: data,
      existingCommerce: existing,
    ),
  );
  if (confirmed != true) return null;

  try {
    return await importList(db, data);
  } catch (e) {
    debugPrint('Erro ao importar lista: $e');
    if (context.mounted) {
      await showListImportError(context, 'Não foi possível importar a lista.');
    }
    return null;
  }
}

/// Snackbar text summarizing an import.
String importSummary(ListImportResult result) {
  final count = result.importedItems;
  final products = count == 1 ? '1 produto importado' : '$count produtos importados';
  final buffer = StringBuffer('Lista importada em "${result.commerce.name}": $products');
  if (result.skippedItems > 0) {
    buffer.write(' (${result.skippedItems} acima do limite ficaram de fora)');
  }
  return buffer.toString();
}

/// Preview of a shared list, shown before importing it.
class ImportListDialog extends StatelessWidget {
  const ImportListDialog({
    super.key,
    required this.data,
    required this.existingCommerce,
  });

  final ListExport data;
  final Commerce? existingCommerce;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final limit = maxItemsForCommerceType(data.commerce.type);
    final itemCount = data.items.length;
    final typeLabel = data.commerce.type == 'vendas' ? 'Vendas' : 'Preços';
    final mutedStyle = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );

    return AlertDialog(
      title: const Text('Importar lista'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Material(
              color: colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.store_outlined,
                          size: 20,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            data.commerce.name,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(typeLabel, style: mutedStyle),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      data.listName.trim().isNotEmpty
                          ? '${data.listName} · ${data.date}'
                          : data.date,
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        itemCount == 1 ? '1 produto' : '$itemCount produtos',
                        if (data.products.isNotEmpty)
                          data.products.length == 1
                              ? '1 código de produto'
                              : '${data.products.length} códigos de produtos',
                      ].join(' · '),
                      style: mutedStyle,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              existingCommerce != null
                  ? 'A lista será adicionada ao comércio "${existingCommerce!.name}".'
                  : 'O comércio "${data.commerce.name}" será criado.',
              style: theme.textTheme.bodyMedium,
            ),
            if (itemCount > limit) ...[
              const SizedBox(height: 8),
              Text(
                'Apenas os primeiros $limit produtos serão importados '
                '(limite da lista).',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Importar'),
        ),
      ],
    );
  }
}
