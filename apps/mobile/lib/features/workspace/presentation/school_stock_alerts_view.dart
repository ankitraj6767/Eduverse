part of 'workspace_screen.dart';

class _SchoolStockAlertsView extends StatefulWidget {
  const _SchoolStockAlertsView({
    required this.school,
    required this.runtime,
    super.key,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_SchoolStockAlertsView> createState() => _SchoolStockAlertsViewState();
}

class _SchoolStockAlertsViewState extends State<_SchoolStockAlertsView> {
  SchoolLowStockAlert? _selected;
  ({SchoolStockAlertCursor after, int page})? _position;

  bool _back() {
    if (_selected == null) return false;
    setState(() => _selected = null);
    return true;
  }

  @override
  void didUpdateWidget(covariant _SchoolStockAlertsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.school.id != oldWidget.school.id ||
        !identical(widget.runtime, oldWidget.runtime)) {
      _selected = null;
      _position = null;
    } else if (!widget.school.canReadStock ||
        !widget.school.canReadStockAlerts) {
      _selected = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    if (selected != null) return _item(selected);
    return _queue();
  }

  Widget
  _queue() => _WorkspacePager<SchoolStockAlertPage, SchoolStockAlertCursor>(
    key: ValueKey(widget.school.id),
    initialPosition: _position,
    load: (after, cancel) => widget.runtime.directory.schoolLowStockAlerts(
      widget.school,
      after: after,
      cancel: cancel,
    ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Low-stock items could not be loaded',
    content: (data, page, first, next) => _List(
      count: data.alerts.length + 4,
      item: (context, index) {
        if (index == 0) {
          return _Heading('Low-stock queue', widget.school.displayName);
        }
        if (index == 1) {
          return const Text(
            'Active items at or below their configured cutoff. Matches can change as stock changes; refresh for the latest first page.',
          );
        }
        if (index == 2) {
          return _WorkspacePageStart(
            page: page,
            first: () {
              _position = null;
              first();
            },
            label: 'Refresh low-stock queue',
          );
        }
        if (index == data.alerts.length + 3) {
          return _WorkspacePageEnd(
            page: page,
            empty: data.alerts.isEmpty
                ? (page == 1
                      ? 'No configured items currently meet their low-stock cutoff.'
                      : 'No more matching items are shown. Refresh to check for changes.')
                : null,
            onNext: data.next == null
                ? null
                : () {
                    final after = data.next!;
                    _position = (after: after, page: page + 1);
                    next(after);
                  },
          );
        }
        final row = data.alerts[index - 3];
        return _StockAlertCard(
          row,
          open: widget.school.canReadStock && widget.school.canReadStockAlerts
              ? () => setState(() => _selected = row)
              : null,
        );
      },
    ),
  );

  Widget _item(
    SchoolLowStockAlert selected,
  ) => _WorkspacePager<SchoolStockItem, Never>(
    load: (_, cancel) => widget.runtime.directory.stockItemFromLowStockAlert(
      widget.school,
      selected,
      cancel: cancel,
    ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'The current stock item could not be loaded',
    content: (row, page, first, _) => _List(
      count: 4,
      item: (context, index) => switch (index) {
        0 => _Heading(row.label, widget.school.displayName),
        1 => Text(
          'Item code: ${row.code}\n'
          'Status: ${row.active ? 'Active' : 'Retired'}\n'
          'On hand at last check: ${_stockQuantity(context, row.quantity, row.unitLabel)}',
        ),
        2 => const Text(
          'This is the recorded stock item, not a fresh check that its low-stock alert still applies.',
        ),
        _ => _WorkspacePageStart(
          page: page,
          first: first,
          label: 'Refresh current stock item',
        ),
      },
    ),
  );
}

class _StockAlertCard extends StatelessWidget {
  const _StockAlertCard(this.row, {this.open});
  final SchoolLowStockAlert row;
  final VoidCallback? open;

  @override
  Widget build(BuildContext context) {
    final onHand = _stockQuantity(context, row.quantity, row.unitLabel);
    final cutoff = _stockQuantity(context, row.threshold, row.unitLabel);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Semantics(
              header: true,
              child: Text(
                row.label,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Text('Item code: ${row.code}'),
            Text('On hand: $onHand'),
            Text('Low-stock cutoff: $cutoff'),
            if (open != null)
              TextButton(
                onPressed: open,
                child: Text(
                  'Open current stock item: ${row.label} (${row.code})',
                ),
              ),
          ],
        ),
      ),
    );
  }
}
