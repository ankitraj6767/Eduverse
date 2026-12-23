part of 'workspace_screen.dart';

class _SchoolStockView extends StatefulWidget {
  const _SchoolStockView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_SchoolStockView> createState() => _SchoolStockViewState();
}

class _SchoolStockViewState extends State<_SchoolStockView> {
  SchoolStockAccess? _access;
  // The code lookup is entered from the register entry, not a stock list
  // cursor; back from the exact item returns to an empty lookup form.
  SchoolStockAccess? _lookupAccess;
  SchoolStockItem? _selection;
  bool _ledger = false;
  bool _summary = false;
  bool _threshold = false;
  bool _recordMovement = false;
  final _thresholdEditor = GlobalKey<_StockThresholdEditorState>();
  StockMovementSelection? _movement;
  ({StockMovementsCursor after, int page})? _ledgerPosition;

  void _clearMovement() {
    _recordMovement=false;
    _selection=null;
    _ledgerPosition=null;
  }

  @override
  void didUpdateWidget(covariant _SchoolStockView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_recordMovement && (!identical(oldWidget.school,widget.school)||
        !identical(oldWidget.runtime,widget.runtime))) {
      _clearMovement();
      _access=null;
      _lookupAccess=null;
    }
  }

  bool _back() {
    if (_access == null && _lookupAccess == null) return false;
    if (_threshold &&
        (_thresholdEditor.currentState?._warnBeforeLeaving() ?? false)) {
      return true;
    }
    setState(() {
      if (_recordMovement) {
        _clearMovement();
      } else if (_threshold) {
        _threshold = false;
      } else if (_summary) {
        _summary = false;
      } else if (_movement != null) {
        _movement = null;
      } else if (_ledger) {
        _ledger = false;
        _ledgerPosition = null;
      } else if (_selection != null) {
        _selection = null;
      } else if (_lookupAccess != null) {
        _lookupAccess = null;
      } else {
        _access = null;
      }
    });
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final lookup = _lookupAccess;
    final access = lookup ?? _access;
    final selected = _selection;
    if (access == null) return _entry();
    if (selected == null && lookup != null) {
      return _SchoolStockCodeLookupView(
        school: widget.school,
        runtime: widget.runtime,
        access: lookup,
        openVerified: (item) {
          if (!identical(_lookupAccess, lookup)) return;
          setState(() => _selection = item);
        },
      );
    }
    if (selected == null) return _list(access);
    if (_recordMovement) {
      final school=widget.school,runtime=widget.runtime;
      return _ReviewedStockMovementView(
        key:ValueKey(('reviewed-stock-movement',school,runtime,selected,runtime.session.generation,runtime.session.protectedReadEpoch)),
        school:school,runtime:runtime,item:selected,close:(){
          if(mounted&&_recordMovement&&identical(widget.school,school)&&identical(widget.runtime,runtime)&&identical(_selection,selected)){
            setState(_clearMovement);
          }
        },
      );
    }
    if (_threshold) {
      return _WorkspacePager<StockThresholdReview, Never>(
        load: (_, cancel) => widget.runtime.directory.stockThresholdReview(
          widget.school,
          selected,
          cancel: cancel,
        ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'The exact low-stock threshold could not be verified',
        content: (review, _, _, _) => _StockThresholdEditor(
          key: _thresholdEditor,
          school: widget.school,
          runtime: widget.runtime,
          review: review,
          leave: () => setState(() => _threshold = false),
        ),
      );
    }
    if (_summary) {
      return _StockMovementSummaryView(
        key: ObjectKey(selected), school: widget.school, runtime: widget.runtime,
        access: access, item: selected,
      );
    }
    final movement = _movement;
    if (movement != null) return _movementRecord(access, movement);
    return _ledger
        ? _movements(access, selected)
        : _detail(access, selected, fromLookup: lookup != null);
  }

  Widget _entry() => _WorkspacePager<SchoolStockAccess, Never>(
    load: (_, cancel) => widget.runtime.directory.schoolStockAccess(
      widget.school,
      cancel: cancel,
    ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Stock register access could not be verified',
    content: (access, _, _, _) => _List(
      count: 4,
      item: (_, index) => switch (index) {
        0 => _Heading('Stock register', widget.school.displayName),
        1 => const Text(
          'Read current recorded quantities and the receipt and usage history for each item.',
        ),
        2 => Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton(
            onPressed: () => setState(() => _access = access),
            child: const Text('Browse stock items'),
          ),
        ),
        _ => Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            onPressed: () => setState(() => _lookupAccess = access),
            child: const Text('Find a stock item by code'),
          ),
        ),
      },
    ),
  );

  Widget _list(
    SchoolStockAccess access,
  ) => _WorkspacePager<StockItemsPage, StockItemsCursor>(
    load: (after, cancel) => widget.runtime.directory.schoolStockItems(
      widget.school,
      access,
      after: after,
      cancel: cancel,
    ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Stock items could not be loaded',
    content: (data, page, first, next) => _List(
      count: data.items.length + 3,
      item: (context, index) {
        if (index == 0) {
          return _Heading('Stock items', widget.school.displayName);
        }
        if (index == 1) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh stock items',
          );
        }
        if (index == data.items.length + 2) {
          return _WorkspacePageEnd(
            page: page,
            empty: data.items.isEmpty
                ? (page == 1
                      ? 'No stock items are recorded.'
                      : 'No more stock items were found.')
                : null,
            onNext: data.next == null ? null : () => next(data.next!),
          );
        }
        final row = data.items[index - 2];
        return Card(
          child: ListTile(
            title: Text(row.label),
            subtitle: Text(
              '${row.code} · ${row.active ? 'Active' : 'Retired'}\n'
              'On hand: ${_stockQuantity(context, row.quantity, row.unitLabel)}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() => _selection = row),
          ),
        );
      },
    ),
  );

  Widget _detail(
    SchoolStockAccess access,
    SchoolStockItem selected, {
    required bool fromLookup,
  }) => _WorkspacePager<SchoolStockItem, Never>(
    load: (_, cancel) => fromLookup
        ? widget.runtime.directory.stockItemOpenedFromCode(
            widget.school,
            access,
            selected,
            cancel: cancel,
          )
        : widget.runtime.directory.schoolStockItem(
            widget.school,
            access,
            selected,
            cancel: cancel,
          ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Stock item could not be loaded',
    content: (row, page, first, _) => _List(
      count: (row.active && widget.school.canReviewStockThreshold ? 6 : 5)+
        (widget.runtime.directory.canReviewStockMovement(widget.school,row)?1:0),
      item: (context, index) => switch (index) {
        0 => _Heading(row.label, widget.school.displayName),
        1 => Text(
          'Item code: ${row.code}\n'
          'Status: ${row.active ? 'Active' : 'Retired'}\n'
          'On hand at last check: ${_stockQuantity(context, row.quantity, row.unitLabel)}',
        ),
        2 => _WorkspacePageStart(
          page: page,
          first: first,
          label: 'Refresh stock item',
        ),
        4 when row.active && widget.school.canReviewStockThreshold => Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            onPressed: () => setState(() {
              _selection = row;
              _threshold = true;
            }),
            child: const Text('Review low-stock threshold'),
          ),
        ),
        _ when index==(row.active&&widget.school.canReviewStockThreshold?6:5)&&
            widget.runtime.directory.canReviewStockMovement(widget.school,row)=>Align(
          alignment:AlignmentDirectional.centerStart,
          child:OutlinedButton(onPressed:(){
            if(mounted&&identical(_selection,selected)&&widget.runtime.directory.canReviewStockMovement(widget.school,row)){
              setState((){_selection=row;_recordMovement=true;});
            }
          },child:const Text('Review receipt or usage movement')),
        ),
        _ when index >= 4 => Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            onPressed: () => setState(() {
              _selection = row;
              _summary = true;
            }),
            child: const Text('Recorded stock movement summary'),
          ),
        ),
        _ => Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            onPressed: () => setState(() {
              _selection = row;
              _ledger = true;
            }),
            child: const Text('View movement history'),
          ),
        ),
      },
    ),
  );

  Widget _movements(
    SchoolStockAccess access,
    SchoolStockItem selected,
  ) => _WorkspacePager<StockMovementsPage, StockMovementsCursor>(
    initialPosition: _ledgerPosition,
    load: (after, cancel) => widget.runtime.directory.schoolStockMovements(
      widget.school,
      access,
      selected,
      after: after,
      cancel: cancel,
    ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Stock movements could not be loaded',
    content: (data, page, first, next) => _List(
      count: data.movements.length + 4,
      item: (context, index) {
        if (index == 0) {
          return _Heading(
            'Movement history',
            '${data.item.label} · ${data.item.code}',
          );
        }
        if (index == 1) {
          return const Text('Recorded school calendar dates, in ledger order.');
        }
        if (index == 2) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh movement history',
          );
        }
        if (index == data.movements.length + 3) {
          return _WorkspacePageEnd(
            page: page,
            empty: data.movements.isEmpty
                ? (page == 1
                      ? 'No movements are recorded for this item.'
                      : 'No more stock movements were found.')
                : null,
            onNext: data.next == null ? null : () => next(data.next!),
          );
        }
        final movement = data.movements[index - 3];
        final entry = data.select(movement);
        final locale = MaterialLocalizations.of(context);
        final unit = data.item.unitLabel;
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
                    '${movement.direction.label}: ${_stockQuantity(context, movement.amount, unit)}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text(locale.formatFullDate(movement.schoolDay)),
                Text(
                  'Before: ${_stockQuantity(context, movement.previousQuantity, unit)}',
                ),
                Text(
                  'After: ${_stockQuantity(context, movement.resultingQuantity, unit)}',
                ),
                if (entry != null)
                  OutlinedButton(
                    onPressed: () => setState(() {
                      final source = data.sourceCursor;
                      _ledgerPosition = source == null
                          ? null
                          : (after: source, page: page);
                      _movement = entry;
                    }),
                    child: const Text('Check recorded movement'),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
  Widget _movementRecord(
    SchoolStockAccess access,
    StockMovementSelection chosen,
  ) => _WorkspacePager<RecordedStockMovement, Never>(
    load: (_, cancel) => widget.runtime.directory.schoolStockMovementRecord(
      widget.school,
      access,
      chosen,
      cancel: cancel,
    ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Recorded movement could not be verified',
    content: (data, page, refresh, _) {
      final movement = data.movement;
      return _List(
        count: 4,
        item: (context, index) {
          final unit = data.item.unitLabel;
          return switch (index) {
            0 => _Heading(
              'Recorded movement check',
              '${data.item.label} · ${data.item.code}',
            ),
            1 => Semantics(
              liveRegion: true,
              child: movement == null
                  ? const Text(
                      'The selected movement could not be verified. This does not mean it was never recorded.',
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        Text(
                          MaterialLocalizations.of(context).formatFullDate(
                            movement.schoolDay,
                          ),
                        ),
                        Text(
                          '${movement.direction.label}: ${_stockQuantity(context, movement.amount, unit)}',
                        ),
                        Text(
                          'Before this movement: ${_stockQuantity(context, movement.previousQuantity, unit)}',
                        ),
                        Text(
                          'After this movement: ${_stockQuantity(context, movement.resultingQuantity, unit)}',
                        ),
                        const Text(
                          'These are historical balances, not current stock.',
                        ),
                      ],
                    ),
            ),
            2 => _WorkspacePageStart(
              page: page,
              first: refresh,
              label: 'Recheck this movement',
            ),
            _ => OutlinedButton(
              onPressed: _back,
              child: const Text('Back to movement history'),
            ),
          };
        },
      );
    },
  );
}

String _stockQuantity(BuildContext context, int value, String unit) =>
    '${MaterialLocalizations.of(context).formatDecimal(value)} $unit';

class _StockMovementSummaryView extends StatefulWidget {
  const _StockMovementSummaryView({super.key, required this.school, required this.runtime,
    required this.access, required this.item});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final SchoolStockAccess access;
  final SchoolStockItem item;

  @override
  State<_StockMovementSummaryView> createState() => _StockMovementSummaryViewState();
}

class _StockMovementSummaryViewState extends State<_StockMovementSummaryView> {
  late final _session = widget.runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  final _from = TextEditingController(), _to = TextEditingController();
  CancelToken? _pending;
  List<RecordedStockDaySummary>? _rows;
  String? _error;
  bool get _current => mounted && identical(widget.runtime.session, _session) &&
      widget.school.canReadStock && _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended && _generation == _session.generation &&
      _epoch == _session.protectedReadEpoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_privacyChanged);
  }

  void _privacyChanged() {
    if (mounted && !_current) {
      setState(() {
        _pending?.cancel();
        _pending = null;
        _rows = null;
        _error = null;
        _from.clear();
        _to.clear();
      });
    }
  }

  @override
  void dispose() {
    _session.removeListener(_privacyChanged);
    _pending?.cancel();
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (!_current || _pending != null) return;
    final from = _from.text, to = _to.text;
    if (recordedStockSummaryRange(from, to) == null) {
      setState(() {
        _rows = null;
        _error = 'Enter 1–31 valid YYYY-MM-DD school dates.';
      });
      return;
    }
    final cancel = CancelToken();
    FocusScope.of(context).unfocus();
    setState(() {
      _pending = cancel;
      _rows = null;
      _error = null;
    });
    try {
      final result = await widget.runtime.directory.recordedStockSummary(
        widget.school, widget.access, widget.item, from, to, cancel: cancel);
      if (!_current || !identical(_pending, cancel) || cancel.isCancelled) return;
      setState(() {
        _rows = result;
        _pending = null;
      });
    } catch (_) {
      if (!_current || !identical(_pending, cancel)) return;
      setState(() {
        _pending = null;
        _error = 'The exact recorded movement summary could not be verified. Check access and the past school dates.';
      });
    }
  }

  Widget _dateField(TextEditingController controller, String label) => TextField(
    controller: controller, enabled: _pending == null, maxLength: 10,
    keyboardType: TextInputType.datetime, autocorrect: false, enableSuggestions: false,
    decoration: InputDecoration(labelText: label, hintText: 'YYYY-MM-DD'),
    onChanged: (_) => setState(() {
      _rows = null;
      _error = null;
    }));

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final rows = _rows, unit = widget.item.unitLabel;
    return ListView(padding: const EdgeInsets.all(16), children: [
      _Heading('Recorded stock movement summary', widget.item.label),
      const Text('Choose 1–31 strictly past school-local dates. Today and future dates are unavailable.'),
      const Text('Recorded receipts and usage only. This is not opening or closing balance, physical stock, availability or valuation. Missing dates do not imply no physical activity.'),
      _dateField(_from, 'From school date'),
      _dateField(_to, 'To school date'),
      FilledButton(onPressed: _pending == null ? _check : null,
        child: const Text('Check recorded stock summary')),
      if (_pending != null) const LinearProgressIndicator(semanticsLabel: 'Checking recorded stock movement summary'),
      if (_error != null) Semantics(liveRegion: true, child: Text(_error!)),
      if (rows != null)
        Semantics(liveRegion: true, child: Text(rows.isEmpty
          ? 'No recorded movements were returned for these dates.'
          : 'Recorded stock movement summary ready. Only stored dates are shown.')),
      if (rows != null)
        for (final row in rows)
          Card(child: ListTile(title: Text(MaterialLocalizations.of(context).formatFullDate(row.day)),
            subtitle: Text('Receipt entries: ${row.receiptCount}\nReceived: ${_stockQuantity(context, row.receivedQuantity, unit)}\nUsage entries: ${row.usedCount}\nUsed: ${_stockQuantity(context, row.usedQuantity, unit)}'))),
    ]);
  }
}
