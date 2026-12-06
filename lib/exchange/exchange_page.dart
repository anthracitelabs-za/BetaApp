import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/exchange/scan_exchange.dart';
import 'package:share_plus/share_plus.dart';

class ExchangePage extends StatefulWidget {
  const ExchangePage({
    super.key,
    required this.scope,
    this.access,
    this.allowImport = true,
    this.exchange,
  });

  final ExchangeScope scope;
  final ValueListenable<bool>? access;
  final bool allowImport;
  final ScanExchange? exchange;

  @override
  State<ExchangePage> createState() => _ExchangePageState();
}

enum _Column {
  raw('Raw code'),
  format('Format'),
  label('Label'),
  scannedAt('Date and time'),
  quantity('Quantity');

  const _Column(this.fieldLabel);
  final String fieldLabel;
}

class _ExchangePageState extends State<ExchangePage> {
  late final _exchange = widget.exchange ?? ScanExchange();
  final _columns = <_Column, int>{};
  ExchangeDocument? _document;
  ExchangePreview? _preview;
  HistoryQuantity? _quantity;
  String? _filename;
  String? _message;
  bool _busy = false;
  bool _committed = false;

  bool get _importAllowed =>
      widget.allowImport &&
      widget.scope.recordId == null &&
      (widget.access?.value ?? true);

  Future<void> _select() async {
    if (_busy || !_importAllowed) return;
    await _perform(() async {
      final selected = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'CSV',
            extensions: ['csv'],
            mimeTypes: ['text/csv'],
            uniformTypeIdentifiers: ['public.comma-separated-values-text'],
          ),
        ],
      );
      if (selected == null) return;
      final copy = File(selected.path);
      final ExchangeDocument document;
      try {
        if (!mounted || !_importAllowed) return;
        document = await _exchange.readDocument(copy);
      } finally {
        await _exchange.releasePickedFile(copy);
      }
      if (!mounted || !_importAllowed) return;
      final auto = document.suggestedMapping;
      setState(() {
        _document = document;
        _filename = selected.name;
        _columns
          ..clear()
          ..addAll({
            if (auto != null) _Column.raw: auto.raw,
            if (auto?.format case final format?) _Column.format: format,
            if (auto?.label case final label?) _Column.label: label,
            if (auto?.scannedAt case final scannedAt?)
              _Column.scannedAt: scannedAt,
            if (auto?.quantity case final quantity?) _Column.quantity: quantity,
          });
        _preview = null;
        _quantity = null;
        _committed = false;
      });
    });
  }

  void _showPreview() {
    final document = _document;
    final raw = _columns[_Column.raw];
    if (document == null || raw == null || !_importAllowed) return;
    final preview = _exchange.mapDocument(
      document,
      ExchangeMapping(
        raw: raw,
        format: _columns[_Column.format],
        label: _columns[_Column.label],
        scannedAt: _columns[_Column.scannedAt],
        quantity: _columns[_Column.quantity],
      ),
    );
    setState(() {
      _preview = preview;
      _quantity = null;
      _message = null;
      _committed = false;
    });
  }

  Future<void> _commit() async {
    final preview = _preview;
    if (preview == null || _busy || _committed || !_importAllowed) return;
    await _perform(() async {
      final count = await _exchange.commit(
        preview,
        widget.scope,
        access: () => _importAllowed,
        quantity: _quantity,
      );
      if (!mounted) return;
      setState(() {
        _committed = true;
        _message = 'Imported $count ${count == 1 ? 'record' : 'records'}.';
      });
    });
  }

  Future<void> _share(ExchangeFormat format, BuildContext anchor) async {
    if (_busy) return;
    final box = anchor.findRenderObject() as RenderBox?;
    final position = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    await _perform(() async {
      final file = await _exchange.export(widget.scope, format);
      try {
        if (!mounted) return;
        await SharePlus.instance.share(
          ShareParams(
            files: [
              XFile(
                file.path,
                mimeType: format == ExchangeFormat.csv
                    ? 'text/csv'
                    : 'text/plain',
              ),
            ],
            fileNameOverrides: ['scans.${format.name}'],
            sharePositionOrigin: position,
          ),
        );
      } finally {
        if (await file.exists()) await file.delete();
      }
    });
  }

  Future<void> _perform(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } on ExchangeIssue catch (issue) {
      if (mounted) setState(() => _message = _issueText(issue));
    } catch (_) {
      if (mounted)
        setState(() => _message = 'Could not complete the file operation.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _issueText(ExchangeIssue issue) =>
      issue.row == null ? issue.message : 'Row ${issue.row} · ${issue.message}';

  Widget _mappingField(_Column column, ExchangeDocument document) {
    return DropdownButtonFormField<int>(
      key: ValueKey((document, column, _columns[column])),
      initialValue: _columns[column] ?? -1,
      isExpanded: true,
      decoration: InputDecoration(labelText: column.fieldLabel),
      items: [
        DropdownMenuItem(
          value: -1,
          child: Text(column == _Column.raw ? 'Select column' : 'Skip column'),
        ),
        for (final (index, name) in document.headings.indexed)
          DropdownMenuItem(
            value: index,
            child: Text(
              name.isEmpty ? 'Column ${index + 1}' : '${index + 1} · $name',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: _busy
          ? null
          : (value) => setState(() {
              if (value == null || value < 0) {
                _columns.remove(column);
              } else {
                _columns[column] = value;
              }
              _preview = null;
              _quantity = null;
              _message = null;
            }),
    );
  }

  Widget _content(BuildContext context) {
    final document = _document;
    final preview = _preview;
    final chooseQuantity =
        widget.scope.batchId == null && (preview?.needsQuantityChoice ?? false);
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final format in ExchangeFormat.values)
                    Builder(
                      builder: (anchor) => OutlinedButton.icon(
                        onPressed: _busy ? null : () => _share(format, anchor),
                        icon: const Icon(Icons.share_outlined),
                        label: Text('Share ${format.name.toUpperCase()}'),
                      ),
                    ),
                ],
              ),
              if (_importAllowed) ...[
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _busy ? null : _select,
                  child: const Text('Choose CSV to import'),
                ),
                if (document != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _filename ?? 'Selected CSV',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  for (final column in _Column.values) ...[
                    const SizedBox(height: 12),
                    _mappingField(column, document),
                  ],
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: _busy || !_columns.containsKey(_Column.raw)
                        ? null
                        : _showPreview,
                    child: const Text('Preview rows'),
                  ),
                ],
                if (preview != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    '${preview.records.length} valid rows · ${preview.issues.length} errors',
                  ),
                  for (final issue in preview.issues.take(20))
                    Text(_issueText(issue)),
                  if (preview.issues.isEmpty)
                    for (final record in preview.records.take(5))
                      ListTile(
                        title: Text(
                          record.raw,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          'Row ${record.row} · ${record.format} · ${record.quantity}',
                        ),
                      ),
                  if (chooseQuantity)
                    DropdownButtonFormField<HistoryQuantity>(
                      key: ValueKey(preview),
                      initialValue: _quantity,
                      decoration: const InputDecoration(
                        labelText: 'Rows with a quantity',
                      ),
                      isExpanded: true,
                      items: const [
                        DropdownMenuItem(
                          value: HistoryQuantity.expand,
                          child: Text('Expand the quantity'),
                        ),
                        DropdownMenuItem(
                          value: HistoryQuantity.onePerRow,
                          child: Text('Keep one record per row'),
                        ),
                      ],
                      onChanged: _busy
                          ? null
                          : (value) => setState(() => _quantity = value),
                    ),
                  FilledButton(
                    onPressed:
                        _busy ||
                            _committed ||
                            preview.issues.isNotEmpty ||
                            (chooseQuantity && _quantity == null)
                        ? null
                        : _commit,
                    child: const Text('Confirm import'),
                  ),
                ],
              ],
              if (_busy) const LinearProgressIndicator(),
              if (_message case final message?)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Semantics(liveRegion: true, child: Text(message)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Import and export')),
    body: widget.access == null
        ? _content(context)
        : ValueListenableBuilder(
            valueListenable: widget.access!,
            builder: (context, _, _) => _content(context),
          ),
  );
}
