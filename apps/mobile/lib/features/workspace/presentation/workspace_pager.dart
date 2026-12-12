part of 'workspace_screen.dart';

class _WorkspacePager<P extends Object, C> extends StatefulWidget {
  const _WorkspacePager({
    super.key,
    required this.load,
    required this.content,
    required this.signOut,
    required this.errorTitle,
    this.initialPosition,
    this.keepPositionOnRefresh = false,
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
  final ({C after, int page})? initialPosition;
  final bool keepPositionOnRefresh;

  @override
  State<_WorkspacePager<P, C>> createState() => _WorkspacePagerState<P, C>();
}

class _WorkspacePagerState<P extends Object, C>
    extends State<_WorkspacePager<P, C>> {
  CancelToken? _request;
  late Future<(P?, Object?)> _result;
  C? _after;
  int _page = 1;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialPosition;
    _start(initial?.after, initial?.page ?? 1);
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
          () => setState(() {
            if (widget.keepPositionOnRefresh) {
              _start(_after, _page);
            } else {
              _start(null, 1);
            }
          }),
          (after) => setState(() => _start(after, _page + 1)),
        ),
      );
    },
  );
}

class _WorkspacePageStart extends StatelessWidget {
  const _WorkspacePageStart({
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

class _WorkspacePageEnd extends StatelessWidget {
  const _WorkspacePageEnd({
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
