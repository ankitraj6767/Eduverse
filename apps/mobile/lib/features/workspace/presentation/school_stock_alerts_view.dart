part of 'workspace_screen.dart';

class _SchoolStockAlertsView extends StatelessWidget {
  const _SchoolStockAlertsView({required this.school, required this.runtime});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<SchoolStockAlertPage, SchoolStockAlertCursor>(
    load: (after, cancel) => runtime.directory.schoolLowStockAlerts(
      school,
      after: after,
      cancel: cancel,
    ),
    signOut: runtime.session.signOut,
    errorTitle: 'Low-stock items could not be loaded',
    content: (data, page, first, next) => _List(
      count: data.alerts.length + 4,
      item: (context, index) {
        if (index == 0) return _Heading('Low-stock queue', school.displayName);
        if (index == 1) {
          return const Text(
            'Active items at or below their configured cutoff. Matches can change as stock changes; refresh for the latest first page.',
          );
        }
        if (index == 2) {
          return _WorkspacePageStart(
            page: page,
            first: first,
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
            onNext: data.next == null ? null : () => next(data.next!),
          );
        }
        return _StockAlertCard(data.alerts[index - 3]);
      },
    ),
  );
}

class _StockAlertCard extends StatelessWidget {
  const _StockAlertCard(this.row);
  final SchoolLowStockAlert row;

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
          ],
        ),
      ),
    );
  }
}
