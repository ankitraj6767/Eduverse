part of 'workspace_screen.dart';

class _FamilyRecordedFeesView extends StatelessWidget {
  const _FamilyRecordedFeesView({
    required this.school,
    required this.runtime,
    required this.family,
    required this.invoice,
    required this.returnToInvoice,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final FamilyAccess family;
  final FamilyInvoiceLink invoice;
  final VoidCallback returnToInvoice;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<FamilyRecordedFeesPage, FamilyReceiptCursor>(
    load: (after, cancel) => runtime.directory.myRecordedFeeReceipts(
      school,
      family,
      invoice,
      after: after,
      cancel: cancel,
    ),
    signOut: runtime.session.signOut,
    errorTitle: 'Recorded receipts could not be loaded',
    content: (data, page, first, next) => _List(
      count: data.receipts.length + 4,
      item: (context, index) {
        if (index == 0) {
          return _Heading(
            'Recorded fee receipts',
            '${school.displayName} · Invoice ${data.invoiceReference}',
          );
        }
        if (index == 1) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh receipts',
          );
        }
        if (index == 2) {
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Text('Invoice total: ${data.formattedInvoiceTotal}'),
                  Text('Recorded payments: ${data.formattedRecordedTotal}'),
                  Text('Remaining on this invoice: ${data.formattedRemaining}'),
                  const Text(
                    'This can include future installments. It is not the amount due today. '
                    'Check the due dates on the issued invoice.',
                  ),
                  const Text(
                    'Only offline payments recorded by the school count. Reversed entries are excluded.',
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton(
                      onPressed: returnToInvoice,
                      child: const Text('Return to issued invoice'),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        if (index == data.receipts.length + 3) {
          return _WorkspacePageEnd(
            page: page,
            empty: data.receipts.isEmpty
                ? (page == 1
                      ? 'No offline payments have been recorded for this invoice.'
                      : 'No more recorded receipts were found.')
                : null,
            onNext: data.next == null ? null : () => next(data.next!),
          );
        }
        final receipt = data.receipts[index - 3];
        final locale = MaterialLocalizations.of(context);
        final date = locale.formatFullDate(receipt.receivedOn);
        String utcTimestamp(DateTime instant) {
          final time = locale.formatTimeOfDay(
            TimeOfDay.fromDateTime(instant),
            alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
          );
          return '${locale.formatFullDate(instant)} at $time UTC';
        }

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Semantics(header: true, child: Text(receipt.reference)),
                Text('Received (school date): $date'),
                Text('Method: ${receipt.method.label}'),
                Text('Amount: ${data.formattedReceipt(receipt)}'),
                Text(
                  receipt.reversed ? 'Status: Reversed' : 'Status: Recorded',
                ),
                if (receipt.reversedAt case final at?)
                  Text('Reversal recorded: ${utcTimestamp(at)}'),
              ],
            ),
          ),
        );
      },
    ),
  );
}
