part of 'workspace_screen.dart';

typedef _FamilyInvoiceListPosition = ({FamilyInvoiceCursor after, int page});
typedef _FamilyInvoicesAtCursor = ({
  FamilyInvoicesPage result,
  FamilyInvoiceCursor? after,
});

class _FamilyInvoicesView extends StatelessWidget {
  const _FamilyInvoicesView({
    required this.school,
    required this.runtime,
    required this.family,
    required this.returnPage,
    required this.select,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final FamilyAccess family;
  final _FamilyInvoiceListPosition? returnPage;
  final void Function(FamilyInvoiceLink, _FamilyInvoiceListPosition?) select;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<_FamilyInvoicesAtCursor, FamilyInvoiceCursor>(
    load: (after, cancel) async => (
      result: await runtime.directory.myFeeInvoices(
        school,
        family,
        after: after,
        cancel: cancel,
      ),
      after: after,
    ),
    initialPosition: returnPage,
    signOut: runtime.session.signOut,
    errorTitle: 'Family invoices could not be loaded',
    content: (loaded, page, first, next) {
      final data = loaded.result;
      final after = loaded.after;
      final position = page > 1 && after != null
          ? (after: after, page: page)
          : null;
      return _List(
        count: data.invoices.length + 3,
        item: (_, index) {
          if (index == 0) {
            return _Heading(
              'Family invoices',
              '${school.displayName} · Issued invoices only',
            );
          }
          if (index == 1) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh invoices',
            );
          }
          if (index < data.invoices.length + 2) {
            final invoice = data.invoices[index - 2];
            return Card(
              child: ListTile(
                leading: const Icon(Icons.receipt_long_outlined),
                title: Text(invoice.studentName),
                subtitle: Text(
                  '${invoice.reference}\nInvoice total: ${invoice.formattedTotal}',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => select(invoice.link, position),
              ),
            );
          }
          return _WorkspacePageEnd(
            page: page,
            empty: data.invoices.isEmpty
                ? (page == 1
                      ? 'No issued invoices are shared with this account.'
                      : 'No more issued invoices were found.')
                : null,
            onNext: data.next == null ? null : () => next(data.next!),
          );
        },
      );
    },
  );
}

class _FamilyInvoiceDetailView extends StatefulWidget {
  const _FamilyInvoiceDetailView({
    required this.school,
    required this.runtime,
    required this.family,
    required this.invoice,
    required this.openReceipts,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final FamilyAccess family;
  final FamilyInvoiceLink invoice;
  final VoidCallback openReceipts;

  @override
  State<_FamilyInvoiceDetailView> createState() =>
      _FamilyInvoiceDetailViewState();
}

class _FamilyInvoiceDetailViewState extends State<_FamilyInvoiceDetailView> {
  bool _lookingUpReceipt = false;

  bool _returnFromReceiptLookup() {
    if (!_lookingUpReceipt) return false;
    setState(() => _lookingUpReceipt = false);
    return true;
  }

  @override
  void didUpdateWidget(covariant _FamilyInvoiceDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.school.id != widget.school.id ||
        !identical(oldWidget.invoice, widget.invoice) ||
        !identical(oldWidget.family, widget.family) ||
        !identical(oldWidget.runtime, widget.runtime)) {
      _lookingUpReceipt = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final family = widget.family;
    final invoice = widget.invoice;
    if (_lookingUpReceipt) {
      return _FamilyReceiptByReferenceView(
        school: school,
        runtime: runtime,
        family: family,
        invoice: invoice,
        returnToInvoice: _returnFromReceiptLookup,
      );
    }
    return _issuedInvoice(school, runtime, family, invoice);
  }

  Widget _issuedInvoice(
    SchoolMembership school,
    WorkspaceRuntime runtime,
    FamilyAccess family,
    FamilyInvoiceLink invoice,
  ) => _WorkspacePager<FamilyInvoiceDetail, Never>(
    load: (_, cancel) => runtime.directory.readMyFeeInvoice(
      school,
      family,
      invoice,
      cancel: cancel,
    ),
    signOut: runtime.session.signOut,
    errorTitle: 'Family invoice could not be loaded',
    content: (data, page, first, _) => _List(
      count: data.lines.length + 5,
      item: (context, index) {
        final record = data.invoice;
        final locale = MaterialLocalizations.of(context);
        if (index == 0) {
          return _Heading(
            'Issued invoice',
            '${record.studentName} · ${school.displayName}',
          );
        }
        if (index == 1) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh invoice',
          );
        }
        if (index == 2) {
          final issued = locale.formatFullDate(record.issuedAt.toLocal());
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                spacing: 8,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Reference: ${record.reference}'),
                  Text('Issued (device time): $issued'),
                  Text('Invoice total: ${record.formattedTotal}'),
                  const Text(
                    'This is the issued amount. It does not show payments or an outstanding balance.',
                  ),
                ],
              ),
            ),
          );
        }
        if (index == 3) {
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: widget.openReceipts,
                icon: const Icon(Icons.receipt_long_outlined),
                label: const Text('View recorded receipts'),
              ),
              OutlinedButton(
                onPressed: () => setState(() => _lookingUpReceipt = true),
                child: const Text('Find a receipt by reference'),
              ),
            ],
          );
        }
        if (index == 4) {
          return const _Heading(
            'Installments',
            'Due dates are the school’s calendar dates.',
          );
        }
        final line = data.lines[index - 5];
        final due = locale.formatFullDate(line.dueOn);
        return Card(
          child: ListTile(
            title: Text(line.label),
            subtitle: Text('Due: $due\n${data.formattedAmount(line)}'),
          ),
        );
      },
    ),
  );
}
