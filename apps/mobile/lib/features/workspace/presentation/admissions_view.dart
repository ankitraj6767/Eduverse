part of 'workspace_screen.dart';

class _AdmissionCasesView extends StatelessWidget {
  const _AdmissionCasesView({
    required this.school,
    required this.runtime,
    required this.select,
    super.key,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ValueChanged<AdmissionCaseLink> select;

  @override
  Widget build(BuildContext context) =>
      _AdmissionsPager<AdmissionCasesPage, AdmissionCaseCursor>(
        load: (after, cancel) => runtime.directory.admissionCases(
          school,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Admissions cases could not be loaded',
        content: (data, page, first, next) => _List(
          count: data.cases.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Admissions cases',
                '${school.displayName} · Read only',
              );
            }
            if (index == 1) {
              return _AdmissionsPageStart(
                page: page,
                first: first,
                label: 'Refresh cases',
              );
            }
            if (index < data.cases.length + 2) {
              final item = data.cases[index - 2];
              return Card(
                child: InkWell(
                  onTap: () => select(item.link),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.applicantName,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text('Reference: ${item.reference}'),
                        Text('Stage: ${item.stageLabel}'),
                        Text('Decision: ${item.outcome.label}'),
                      ],
                    ),
                  ),
                ),
              );
            }
            return _AdmissionsPageEnd(
              page: page,
              empty: data.cases.isEmpty
                  ? 'No admissions cases were found on this page.'
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          },
        ),
      );
}

typedef _AdmissionDetailPage = (
  AdmissionCase,
  Map<String, String>,
  AdmissionHistoryPage,
);

class _AdmissionDetailView extends StatelessWidget {
  const _AdmissionDetailView({
    required this.school,
    required this.selection,
    required this.runtime,
    super.key,
  });
  final SchoolMembership school;
  final AdmissionCaseLink selection;
  final WorkspaceRuntime runtime;

  Future<_AdmissionDetailPage> _load(
    AdmissionHistoryCursor? after,
    CancelToken cancel,
  ) async {
    final directory = runtime.directory;
    final detail = await directory.readAdmissionCase(
      school,
      selection,
      cancel: cancel,
    );
    final labels = await directory.admissionStageLabels(
      school,
      selection,
      cancel: cancel,
    );
    final history = await directory.admissionHistory(
      school,
      selection,
      after: after,
      cancel: cancel,
    );
    for (final record in history.records) {
      final previous = record.previousStage;
      if (!labels.containsKey(record.nextStage) ||
          (previous != null && !labels.containsKey(previous))) {
        throw const DirectoryFailure(DirectoryFailureKind.invalidResponse);
      }
    }
    return (detail, labels, history);
  }

  @override
  Widget build(
    BuildContext context,
  ) => _AdmissionsPager<_AdmissionDetailPage, AdmissionHistoryCursor>(
    load: _load,
    signOut: runtime.session.signOut,
    errorTitle: 'Admission case could not be loaded',
    content: (data, page, first, next) {
      final (detail, stages, history) = data;
      return _List(
        count: history.records.length + 4,
        item: (_, index) {
          if (index == 0) {
            return _Heading(
              detail.applicantName,
              'Reference: ${detail.reference}',
            );
          }
          if (index == 1) {
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Stage: ${detail.stageLabel}'),
                    Text('Decision: ${detail.outcome.label}'),
                    const SizedBox(height: 8),
                    const Text(
                      'An admission decision is not an enrollment confirmation.',
                    ),
                  ],
                ),
              ),
            );
          }
          if (index == 2) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _Heading(
                  'Stage history',
                  'Times shown in this device’s time zone.',
                ),
                _AdmissionsPageStart(
                  page: page,
                  first: first,
                  label: 'Refresh case',
                ),
              ],
            );
          }
          if (index < history.records.length + 3) {
            final record = history.records[index - 3];
            final when = record.occurredAt.toLocal();
            final locale = MaterialLocalizations.of(context);
            final date = locale.formatFullDate(when);
            final time = locale.formatTimeOfDay(TimeOfDay.fromDateTime(when));
            final previous = record.previousStage;
            final stage = stages[record.nextStage]!;
            return Card(
              child: ListTile(
                title: Text(
                  previous == null
                      ? 'Started in $stage'
                      : 'From ${stages[previous]} to $stage',
                ),
                subtitle: Text('$date · $time'),
              ),
            );
          }
          return _AdmissionsPageEnd(
            page: page,
            empty: history.records.isEmpty
                ? 'No stage changes were found on this page.'
                : null,
            onNext: history.next == null ? null : () => next(history.next!),
          );
        },
      );
    },
  );
}

class _AdmissionsPager<P extends Object, C> extends StatefulWidget {
  const _AdmissionsPager({
    required this.load,
    required this.content,
    required this.signOut,
    required this.errorTitle,
  });
  final Future<P> Function(C? after, CancelToken cancel) load;
  final Widget Function(
    P data,
    int page,
    VoidCallback first,
    ValueChanged<C> next,
  )
  content;
  final VoidCallback signOut;
  final String errorTitle;

  @override
  State<_AdmissionsPager<P, C>> createState() => _AdmissionsPagerState<P, C>();
}

class _AdmissionsPagerState<P extends Object, C>
    extends State<_AdmissionsPager<P, C>> {
  CancelToken? _request;
  late Future<(P?, Object?)> _result;
  C? _after;
  int _page = 1;

  @override
  void initState() {
    super.initState();
    _start(null, 1);
  }

  void _start(C? after, int page) {
    _request?.cancel();
    final cancel = _request = CancelToken();
    _after = after;
    _page = page;
    // Observe errors immediately; a fast rejection can otherwise arrive before
    // the next frame re-attaches FutureBuilder to this request.
    _result = Future<P>.sync(() => widget.load(after, cancel))
        .then<(P?, Object?)>(
          (data) => (data, null),
          onError: (Object error, StackTrace _) => (null, error),
        );
  }

  @override
  void dispose() {
    _request?.cancel();
    _after = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _result,
    builder: (_, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const _Busy();
      }
      final (data, error) = snapshot.requireData;
      if (error != null) {
        return Semantics(
          liveRegion: true,
          child: _ErrorNotice(
            error,
            retry: () => setState(() => _start(_after, _page)),
            signOut: widget.signOut,
            unavailableTitle: widget.errorTitle,
          ),
        );
      }
      return KeyedSubtree(
        key: ValueKey(_page),
        child: widget.content(
          data!,
          _page,
          () => setState(() => _start(null, 1)),
          (after) => setState(() => _start(after, _page + 1)),
        ),
      );
    },
  );
}

class _AdmissionsPageStart extends StatelessWidget {
  const _AdmissionsPageStart({
    required this.page,
    required this.first,
    required this.label,
  });
  final int page;
  final VoidCallback first;
  final String label;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: OutlinedButton(
      onPressed: first,
      child: Text(page == 1 ? label : 'Return to first page'),
    ),
  );
}

class _AdmissionsPageEnd extends StatelessWidget {
  const _AdmissionsPageEnd({
    required this.page,
    required this.empty,
    required this.onNext,
  });
  final int page;
  final String? empty;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(liveRegion: true, child: Text(empty ?? 'Page $page')),
      if (onNext != null)
        FilledButton(onPressed: onNext, child: const Text('Next page')),
    ],
  );
}
