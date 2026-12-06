import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/batch/batch_controller.dart';
import 'package:qrscanner/batch/batch_repository.dart';
import 'package:qrscanner/exchange/exchange_page.dart';
import 'package:qrscanner/exchange/scan_exchange.dart';
import 'package:qrscanner/scanner/camera_page.dart';
import 'package:qrscanner/scanner/capture_port.dart';

class BatchPage extends StatefulWidget {
  const BatchPage({
    super.key,
    required this.repository,
    this.access,
    this.capturePort,
  });

  final BatchRepository repository;
  final ValueListenable<bool>? access;
  final CapturePort Function()? capturePort;

  @override
  State<BatchPage> createState() => _BatchPageState();
}

class _BatchPageState extends State<BatchPage> {
  late Future<List<BatchSession>> _sessions = widget.repository.sessions();
  bool _busy = false;

  bool get _writable => widget.access?.value ?? true;

  void _refresh() => setState(() => _sessions = widget.repository.sessions());

  Future<void> _start() async {
    if (_busy || !_writable) return;
    final choice = await showDialog<({String title, BatchMode mode})>(
      context: context,
      builder: (_) => const _BatchNameDialog(),
    );
    if (!mounted || choice == null || !_writable) return;
    setState(() => _busy = true);
    try {
      final snapshot = await widget.repository.start(
        choice.title,
        choice.mode,
        access: () => _writable,
      );
      if (!mounted) return;
      await _open(snapshot.session);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not start the batch.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(BatchSession session) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _BatchReview(
          repository: widget.repository,
          id: session.id,
          access: widget.access,
          capturePort: widget.capturePort,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _delete(BatchSession session) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Delete batch?'),
          content: Text('Delete “${session.title}” and all its captures?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete batch'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      await widget.repository.deleteSession(session.id);
      if (mounted) _refresh();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not delete the batch.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Batches')),
    body: _AccessView(
      access: widget.access,
      builder: (context, writable) => FutureBuilder<List<BatchSession>>(
        future: _sessions,
        builder: (context, snapshot) => _BatchList(
          children: [
            FilledButton(
              onPressed: writable && !_busy ? _start : null,
              child: const Text('New batch'),
            ),
            if (!writable) const Text('Saved batches are available to review.'),
            if (snapshot.hasError)
              OutlinedButton(
                onPressed: _refresh,
                child: const Text('Could not load batches. Retry'),
              )
            else if (snapshot.connectionState != ConnectionState.done)
              const LinearProgressIndicator()
            else if (snapshot.data case final sessions?)
              if (sessions.isEmpty)
                const Text('No batches yet.')
              else
                for (final session in sessions)
                  ListTile(
                    title: Text(session.title),
                    subtitle: Text(
                      session.closedAtMs == null ? 'In progress' : 'Stopped',
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'Delete ${session.title}',
                      onPressed: _busy ? null : () => _delete(session),
                    ),
                    onTap: _busy ? null : () => _open(session),
                  ),
          ],
        ),
      ),
    ),
  );
}

class _BatchReview extends StatefulWidget {
  const _BatchReview({
    required this.repository,
    required this.id,
    required this.access,
    required this.capturePort,
  });

  final BatchRepository repository;
  final int id;
  final ValueListenable<bool>? access;
  final CapturePort Function()? capturePort;

  @override
  State<_BatchReview> createState() => _BatchReviewState();
}

class _BatchReviewState extends State<_BatchReview> {
  late Future<({BatchSnapshot snapshot, List<BatchEvent> events})> _review =
      _load();
  final _moreEvents = <BatchEvent>[];
  bool _busy = false;
  bool _noMore = false;

  bool get _writable => widget.access?.value ?? true;

  Future<({BatchSnapshot snapshot, List<BatchEvent> events})> _load() async {
    final snapshot = await widget.repository.read(widget.id);
    return (
      snapshot: snapshot,
      events: await widget.repository.events(widget.id),
    );
  }

  void _refresh() => setState(() {
    _moreEvents.clear();
    _noMore = false;
    _review = _load();
  });

  Future<void> _act(Future<void> Function() action) async {
    if (_busy || !_writable) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) _notice('Could not update the batch.');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _refresh();
      }
    }
  }

  Future<void> _capture(BatchSnapshot snapshot) => _act(() async {
    final live = snapshot.session.closedAtMs == null
        ? snapshot
        : await widget.repository.resume(widget.id, access: () => _writable);
    if (!mounted || !_writable) return;
    final controller = BatchController(
      repository: widget.repository,
      initial: live,
      access: () => _writable,
      accessChanges: widget.access,
    );
    try {
      final port = widget.capturePort?.call();
      final route = MaterialPageRoute<void>(
        builder: (_) => CameraPage(batch: controller, capturePort: port),
      );
      await Navigator.of(context).push(route);
      await route.completed;
      await controller.settle();
      if (mounted && controller.canRetry)
        _notice('A capture could not be saved.');
    } finally {
      controller.dispose();
    }
  });

  Future<void> _rename(BatchSession session) async {
    final choice = await showDialog<({String title, BatchMode mode})>(
      context: context,
      builder: (_) => _BatchNameDialog(session: session),
    );
    if (choice == null || !mounted) return;
    await _act(
      () => widget.repository.rename(
        widget.id,
        choice.title,
        access: () => _writable,
      ),
    );
  }

  Future<void> _loadMore(int beforeId) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final events = await widget.repository.events(
        widget.id,
        beforeId: beforeId,
      );
      if (!mounted) return;
      setState(() {
        _moreEvents.addAll(events);
        _noMore = events.length < 50;
      });
    } catch (_) {
      if (mounted) _notice('Could not load more captures.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _openExchange(BatchSession session) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ExchangePage(
          scope: ExchangeScope.batch(session.id),
          access: widget.access,
          allowImport: session.closedAtMs == null,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Review batch')),
    body: _AccessView(
      access: widget.access,
      builder: (context, writable) => FutureBuilder(
        future: _review,
        builder: (context, result) {
          if (result.hasError) {
            return _BatchList(
              children: [
                OutlinedButton(
                  onPressed: _refresh,
                  child: const Text('Could not load batch. Retry'),
                ),
              ],
            );
          }
          if (result.data == null)
            return const Center(child: CircularProgressIndicator());
          final (snapshot: snapshot, events: firstPage) = result.data!;
          final events = [...firstPage, ..._moreEvents];
          final session = snapshot.session;
          final changes = writable && !_busy;
          return _BatchList(
            children: [
              Text(
                session.title,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(
                session.mode == BatchMode.count
                    ? 'Count repeats'
                    : 'Ignore repeats',
              ),
              Text(
                '${snapshot.total} ${snapshot.total == 1 ? 'item' : 'items'} · ${snapshot.distinct} unique',
              ),
              if (snapshot.last case final latest?)
                Text(
                  'Last capture · ${latest.raw}',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              if (!writable)
                const Text('Read-only batch. Undo is unavailable.')
              else if (snapshot.total == 0)
                const Text('Undo is unavailable until a capture is saved.'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: changes ? () => _capture(snapshot) : null,
                    child: const Text('Resume capture'),
                  ),
                  OutlinedButton(
                    onPressed: changes && snapshot.total > 0
                        ? () => _act(
                            () => widget.repository.undoLast(
                              widget.id,
                              access: () => _writable,
                            ),
                          )
                        : null,
                    child: const Text('Undo last capture'),
                  ),
                  TextButton(
                    onPressed: changes ? () => _rename(session) : null,
                    child: const Text('Rename'),
                  ),
                  TextButton(
                    onPressed: _busy ? null : () => _openExchange(session),
                    child: const Text('Import and export'),
                  ),
                  if (session.closedAtMs == null)
                    TextButton(
                      onPressed: changes
                          ? () => _act(
                              () => widget.repository.stop(
                                widget.id,
                                access: () => _writable,
                              ),
                            )
                          : null,
                      child: const Text('Stop batch'),
                    ),
                ],
              ),
              if (events.isEmpty) const Text('No captures in this batch.'),
              for (final event in events)
                ListTile(
                  title: SelectableText(event.raw),
                  subtitle: Text(event.format),
                ),
              if (events.isNotEmpty && events.length % 50 == 0 && !_noMore)
                OutlinedButton(
                  onPressed: _busy ? null : () => _loadMore(events.last.id),
                  child: const Text('Load more captures'),
                ),
            ],
          );
        },
      ),
    ),
  );
}

class _BatchNameDialog extends StatefulWidget {
  const _BatchNameDialog({this.session});

  final BatchSession? session;

  @override
  State<_BatchNameDialog> createState() => _BatchNameDialogState();
}

class _BatchNameDialogState extends State<_BatchNameDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.session?.title);
  late BatchMode _mode = widget.session?.mode ?? BatchMode.count;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    if (_form.currentState!.validate()) {
      Navigator.pop(context, (title: _name.text, mode: _mode));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.session == null ? 'New batch' : 'Rename batch'),
    content: Form(
      key: _form,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _name,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Batch name'),
              validator: (input) {
                try {
                  BatchRepository.validateTitle(input ?? '');
                  return null;
                } on FormatException catch (error) {
                  return error.message.toString();
                }
              },
            ),
            if (widget.session == null)
              DropdownButtonFormField<BatchMode>(
                initialValue: _mode,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Duplicate handling',
                ),
                items: const [
                  DropdownMenuItem(
                    value: BatchMode.count,
                    child: Text('Count repeats'),
                  ),
                  DropdownMenuItem(
                    value: BatchMode.ignore,
                    child: Text('Ignore repeats'),
                  ),
                ],
                onChanged: (mode) {
                  if (mode != null) _mode = mode;
                },
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _submit,
        child: Text(widget.session == null ? 'Create batch' : 'Save name'),
      ),
    ],
  );
}

class _AccessView extends StatelessWidget {
  const _AccessView({required this.access, required this.builder});

  final ValueListenable<bool>? access;
  final Widget Function(BuildContext, bool) builder;

  @override
  Widget build(BuildContext context) {
    if (access case final live?) {
      return ValueListenableBuilder(
        valueListenable: live,
        builder: (context, writable, _) => builder(context, writable),
      );
    }
    return builder(context, true);
  }
}

class _BatchList extends StatelessWidget {
  const _BatchList({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final child in children)
              Padding(padding: const EdgeInsets.only(bottom: 12), child: child),
          ],
        ),
      ),
    ),
  );
}
