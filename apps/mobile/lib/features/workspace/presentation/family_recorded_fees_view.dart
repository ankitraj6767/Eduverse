part of 'workspace_screen.dart';

class _FamilyRecordedFeesView extends StatefulWidget {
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
  State<_FamilyRecordedFeesView> createState() => _FamilyRecordedFeesViewState();
}

class _FamilyRecordedFeesViewState extends State<_FamilyRecordedFeesView> {
  FamilyFeeReceipt? _selected;
  ({FamilyReceiptCursor after, int page})? _position;

  @override
  void didUpdateWidget(covariant _FamilyRecordedFeesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.school.id != widget.school.id ||
        !identical(oldWidget.invoice, widget.invoice) ||
        !identical(oldWidget.family, widget.family) ||
        !identical(oldWidget.runtime, widget.runtime)) {
      _selected = null;
      _position = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final family = widget.family;
    final invoice = widget.invoice;
    final selected = _selected;
    if (selected != null) {
      return _AcademicBrowse<ExactFamilyFeeReceipt>(
        key: ObjectKey(selected),
        title: 'Current recorded receipt',
        subtitle: school.displayName,
        empty: 'This exact receipt could not be verified on this invoice.',
        load: (cancel) async {
          final fresh = await runtime.directory.recheckMyRecordedReceipt(
            school,
            family,
            invoice,
            selected,
            cancel: cancel,
          );
          return [?fresh];
        },
        signOut: runtime.session.signOut,
        refreshLabel: 'Recheck this receipt',
        headerAction: Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            onPressed: () => setState(() => _selected = null),
            child: const Text('Back to recorded receipts'),
          ),
        ),
        row: (context, verified) => _familyFeeReceiptCard(
          context,
          verified.receipt,
          verified.formattedAmount,
          exact: true,
        ),
      );
    }
    return _WorkspacePager<
      ({FamilyRecordedFeesPage ledger, FamilyReceiptCursor? after}),
      FamilyReceiptCursor
    >(
      initialPosition: _position,
      load: (after, cancel) async => (
        ledger: await runtime.directory.myRecordedFeeReceipts(
          school,
          family,
          invoice,
          after: after,
          cancel: cancel,
        ),
        after: after,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Recorded receipts could not be loaded',
      content: (loaded, page, first, next) {
        final data = loaded.ledger;
        return _List(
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
                      Text(
                        'Remaining on this invoice: ${data.formattedRemaining}',
                      ),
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
                          onPressed: widget.returnToInvoice,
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
            return _familyFeeReceiptCard(
              context,
              receipt,
              data.formattedReceipt(receipt),
              onCheck: () => setState(() {
                final after = loaded.after;
                _position = after == null ? null : (after: after, page: page);
                _selected = receipt;
              }),
            );
          },
        );
      },
    );
  }
}

class _FamilyReceiptByReferenceView extends StatefulWidget {
  const _FamilyReceiptByReferenceView({
    required this.school,
    required this.runtime,
    required this.family,
    required this.invoice,
    required this.returnToInvoice,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final FamilyAccess family;
  final FamilyInvoiceLink invoice;
  final VoidCallback returnToInvoice;

  @override
  State<_FamilyReceiptByReferenceView> createState() =>
      _FamilyReceiptByReferenceViewState();
}

class _FamilyReceiptByReferenceViewState
    extends State<_FamilyReceiptByReferenceView> {
  final _input = TextEditingController();
  bool _invalidReference = false;
  CancelToken? _cancel;
  Future<ExactFamilyFeeReceipt?>? _result;
  late final WorkspaceSession _session;
  late final int _generation;
  late final int _epoch;

  @override
  void initState() {
    super.initState();
    _session = widget.runtime.session;
    _generation = _session.generation;
    _epoch = _session.protectedReadEpoch;
  }

  bool get _current =>
      _session.phase == SessionPhase.signedIn &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch &&
      !_session.protectedReadsSuspended;

  void _check() {
    if (!_current || _result != null) return;
    final reference = _input.text;
    if (!isFamilyReceiptReference(reference)) {
      setState(() => _invalidReference = true);
      return;
    }
    final cancel = _cancel = CancelToken();
    final directory = widget.runtime.directory;
    final result = directory
        .checkMyRecordedReceiptReference(
          widget.school,
          widget.family,
          widget.invoice,
          reference,
          cancel: cancel,
        )
        .then<ExactFamilyFeeReceipt?>(
          (receipt) => _current && !cancel.isCancelled ? receipt : null,
          onError: (Object _, StackTrace _) => null,
        );
    _input.clear();
    FocusScope.of(context).unfocus();
    setState(() {
      _result = result;
    });
  }

  @override
  void dispose() {
    _cancel?.cancel();
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return _List(
      count: 3,
      item: (context, index) {
        if (index == 0) {
          return _Heading('Find a recorded receipt', widget.school.displayName);
        }
        if (index == 1) {
          return Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: widget.returnToInvoice,
              child: const Text('Back to issued invoice'),
            ),
          );
        }
        if (!_current) {
          return const Text(
            'This exact receipt could not be verified on this invoice.',
          );
        }
        if (result != null) {
          return FutureBuilder<ExactFamilyFeeReceipt?>(
            future: result,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const _Busy();
              }
              final verified = snapshot.data;
              if (!_current || verified == null) {
                return const Text(
                  'This exact receipt could not be verified on this invoice.',
                );
              }
              return _familyFeeReceiptCard(
                context,
                verified.receipt,
                verified.formattedAmount,
                exact: true,
              );
            },
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            const Text(
              'Enter the full receipt reference from the school, starting with RCPT-.',
            ),
            TextField(
              controller: _input,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _check(),
              onChanged: (_) {
                if (_invalidReference) {
                  setState(() => _invalidReference = false);
                }
              },
              decoration: InputDecoration(
                labelText: 'Receipt reference',
                errorText: _invalidReference
                    ? 'Enter a complete, valid receipt reference.'
                    : null,
              ),
            ),
            OutlinedButton(
              onPressed: _check,
              child: const Text('Check recorded receipt'),
            ),
          ],
        );
      },
    );
  }
}

Widget _familyFeeReceiptCard(
  BuildContext context,
  FamilyFeeReceipt receipt,
  String amount, {
  VoidCallback? onCheck,
  bool exact = false,
}) {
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
          Text('Amount: $amount'),
          Text(receipt.reversed ? 'Status: Reversed' : 'Status: Recorded'),
          if (receipt.reversedAt case final at?)
            Text('Reversal recorded: ${utcTimestamp(at)}'),
          if (exact)
            const Text(
              'This is the school’s recorded status for this receipt only. '
              'It does not confirm another attempt, that the invoice is paid in full, or any refund.',
            ),
          if (onCheck != null)
            OutlinedButton(
              onPressed: onCheck,
              child: const Text('Check this receipt'),
            ),
        ],
      ),
    ),
  );
}
