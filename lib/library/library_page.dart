import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/create/qr_maker.dart';
import 'package:qrscanner/exchange/exchange_page.dart';
import 'package:qrscanner/exchange/scan_exchange.dart';
import 'package:qrscanner/library/library_repository.dart';
import 'package:qrscanner/scanner/payload.dart';
import 'package:qrscanner/scanner/result_page.dart';

enum _LibrarySection { history, favorites, created }

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, required this.repository, this.access});

  final LibraryRepository repository;
  final ValueListenable<bool>? access;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  final _search = TextEditingController();
  List<HistoryRecord> _history = [];
  List<CreatedCode> _created = [];
  _LibrarySection _section = _LibrarySection.history;
  int _request = 0;
  bool _loading = true;
  bool _more = false;
  bool _failed = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    final request = ++_request;
    final section = _section;
    setState(() {
      _loading = true;
      _failed = false;
      if (!more) {
        _history = [];
        _created = [];
        _more = false;
      }
    });
    try {
      if (section == _LibrarySection.created) {
        final rows = await widget.repository.createdCodes(
          before: more ? _created.lastOrNull : null,
        );
        if (!mounted || request != _request) return;
        setState(() {
          _created = [..._created, ...rows];
          _more = rows.length == LibraryRepository.pageSize;
        });
      } else {
        final rows = await widget.repository.search(
          query: _search.text,
          favoritesOnly: section == _LibrarySection.favorites,
          before: more ? _history.lastOrNull : null,
        );
        if (!mounted || request != _request) return;
        setState(() {
          _history = [..._history, ...rows];
          _more = rows.length == LibraryRepository.pageSize;
        });
      }
    } catch (_) {
      if (mounted && request == _request) setState(() => _failed = true);
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  void _changeSection(_LibrarySection section) {
    if (_section == section) return;
    _debounce?.cancel();
    setState(() => _section = section);
    unawaited(_load());
  }

  void _changeQuery(String _) {
    _debounce?.cancel();
    _request++;
    _debounce = Timer(const Duration(milliseconds: 180), () {
      if (mounted) unawaited(_load());
    });
  }

  Future<void> _mutate(Future<void> Function() action) async {
    try {
      await action();
      if (mounted) await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update the library.')),
        );
      }
    }
  }

  Future<void> _confirmClear() async {
    final clear = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear scan history?'),
        content: const Text('This deletes every scan and favorite in history.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear history'),
          ),
        ],
      ),
    );
    if (clear == true && mounted) await _mutate(widget.repository.clearHistory);
  }

  void _openRecord(HistoryRecord record) {
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (context) => Scaffold(
            appBar: AppBar(title: const Text('Saved scan')),
            body: SafeArea(child: ResultPreview(capture: record.capture)),
          ),
        ),
      ),
    );
  }

  void _openCreated(CreatedCode code) {
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (context) => _SavedQrPage(code: code)),
      ),
    );
  }

  Future<void> _openExchange({int? recordId}) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ExchangePage(
          scope: ExchangeScope.history(recordId: recordId),
          access: widget.access,
        ),
      ),
    );
    if (mounted && recordId == null) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final created = _section == _LibrarySection.created;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Library'),
        actions: [
          IconButton(
            tooltip: 'Import and export scans',
            onPressed: _openExchange,
            icon: const Icon(Icons.import_export),
          ),
        ],
      ),
      body: SafeArea(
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
                    for (final (section, label) in const [
                      (_LibrarySection.history, 'History'),
                      (_LibrarySection.favorites, 'Favorites'),
                      (_LibrarySection.created, 'Saved QR codes'),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        selected: _section == section,
                        onSelected: (_) => _changeSection(section),
                      ),
                  ],
                ),
                if (!created) ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: _search,
                    onChanged: _changeQuery,
                    decoration: const InputDecoration(
                      labelText: 'Search scans',
                      prefixIcon: Icon(Icons.search),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                if (_loading) const LinearProgressIndicator(),
                if (_failed)
                  OutlinedButton(
                    onPressed: _load,
                    child: const Text('Could not load records. Retry'),
                  )
                else if (!_loading &&
                    (created ? _created.isEmpty : _history.isEmpty))
                  Text(created ? 'No saved QR codes.' : 'No matching scans.'),
                if (created)
                  for (final record in _created)
                    ListTile(
                      title: Text(
                        record.label.isEmpty ? record.raw : record.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(record.kind),
                      onTap: () => _openCreated(record),
                      trailing: IconButton(
                        tooltip: 'Delete saved QR code',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _mutate(
                          () => widget.repository.deleteCreatedCode(record.id),
                        ),
                      ),
                    )
                else
                  for (final record in _history)
                    _HistoryTile(
                      record: record,
                      open: () => _openRecord(record),
                      favorite: () => _mutate(
                        () => widget.repository.setFavorite(
                          record.id,
                          !record.favorite,
                        ),
                      ),
                      delete: () => _mutate(
                        () => widget.repository.deleteHistory(record.id),
                      ),
                      export: () => _openExchange(recordId: record.id),
                    ),
                if (_more)
                  OutlinedButton(
                    onPressed: _loading ? null : () => _load(more: true),
                    child: const Text('Load more'),
                  ),
                if (_section == _LibrarySection.history && _history.isNotEmpty)
                  TextButton(
                    onPressed: _confirmClear,
                    child: const Text('Clear all history'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.record,
    required this.open,
    required this.favorite,
    required this.delete,
    required this.export,
  });

  final HistoryRecord record;
  final VoidCallback open;
  final VoidCallback favorite;
  final VoidCallback export;
  final VoidCallback delete;

  @override
  Widget build(BuildContext context) {
    final payload = parseCapture(record.capture);
    return ListTile(
      title: Text(
        record.label.isEmpty ? payload.display : record.label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(record.format),
      onTap: open,
      trailing: PopupMenuButton<String>(
        tooltip: 'Scan actions',
        onSelected: (action) {
          switch (action) {
            case 'favorite':
              favorite();
            case 'export':
              export();
            case 'delete':
              delete();
          }
        },
        itemBuilder: (context) => [
          PopupMenuItem(
            value: 'favorite',
            child: Text(
              record.favorite ? 'Remove from Favorites' : 'Add to Favorites',
            ),
          ),
          const PopupMenuItem(value: 'export', child: Text('Export scan')),
          const PopupMenuItem(value: 'delete', child: Text('Delete scan')),
        ],
      ),
    );
  }
}

class _SavedQrPage extends StatefulWidget {
  const _SavedQrPage({required this.code});

  final CreatedCode code;

  @override
  State<_SavedQrPage> createState() => _SavedQrPageState();
}

class _SavedQrPageState extends State<_SavedQrPage> {
  late final Future<Uint8List> _png = _render();

  Future<Uint8List> _render() => const QrMaker()
      .build(
        QrFormData(
          PayloadKind.text,
          {'text': widget.code.raw},
          foreground: Color(widget.code.foregroundArgb),
          background: Color(widget.code.backgroundArgb),
        ),
      )
      .toPng();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Saved QR code')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              SelectableText(widget.code.raw),
              const SizedBox(height: 16),
              FutureBuilder<Uint8List>(
                future: _png,
                builder: (context, snapshot) {
                  if (snapshot.data case final bytes?) {
                    return Center(
                      child: Image.memory(
                        bytes,
                        width: 320,
                        semanticLabel: 'Saved QR code image',
                      ),
                    );
                  }
                  return snapshot.hasError
                      ? const Text('Could not render the saved QR code.')
                      : const LinearProgressIndicator();
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class LibrarySettingsPage extends StatefulWidget {
  const LibrarySettingsPage({
    super.key,
    required this.repository,
    required this.preferences,
    required this.onPreferences,
  });

  final LibraryRepository repository;
  final LibraryPreferences preferences;
  final ValueChanged<LibraryPreferences> onPreferences;

  @override
  State<LibrarySettingsPage> createState() => _LibrarySettingsPageState();
}

class _LibrarySettingsPageState extends State<LibrarySettingsPage> {
  late LibraryPreferences _preferences = widget.preferences;
  bool _saving = false;

  Future<void> _update(Future<void> Function() write) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await write();
      final preferences = await widget.repository.readPreferences();
      widget.onPreferences(preferences);
      if (mounted) setState(() => _preferences = preferences);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save the setting.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _changeHistory(bool enabled) async {
    if (enabled) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Turn on history capture?'),
          content: const Text(
            'Camera scans will be saved on this device. Wi-Fi credentials are excluded.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Turn on'),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
    }
    await _update(() => widget.repository.setHistoryEnabled(enabled));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SwitchListTile(
                title: const Text('History capture'),
                value: _preferences.historyEnabled,
                onChanged: _saving ? null : _changeHistory,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<ScannerAppearance>(
                key: ValueKey(_preferences.appearance),
                initialValue: _preferences.appearance,
                decoration: const InputDecoration(labelText: 'Appearance'),
                onChanged: _saving
                    ? null
                    : (value) {
                        if (value != null)
                          unawaited(
                            _update(
                              () => widget.repository.setAppearance(value),
                            ),
                          );
                      },
                items: const [
                  DropdownMenuItem(
                    value: ScannerAppearance.system,
                    child: Text('System'),
                  ),
                  DropdownMenuItem(
                    value: ScannerAppearance.light,
                    child: Text('Light'),
                  ),
                  DropdownMenuItem(
                    value: ScannerAppearance.dark,
                    child: Text('Dark'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<ScannerAccent>(
                key: ValueKey(_preferences.accent),
                initialValue: _preferences.accent,
                decoration: const InputDecoration(labelText: 'Accent color'),
                onChanged: _saving
                    ? null
                    : (value) {
                        if (value != null)
                          unawaited(
                            _update(() => widget.repository.setAccent(value)),
                          );
                      },
                items: const [
                  DropdownMenuItem(
                    value: ScannerAccent.teal,
                    child: Text('Teal'),
                  ),
                  DropdownMenuItem(
                    value: ScannerAccent.blue,
                    child: Text('Blue'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
