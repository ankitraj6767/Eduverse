part of 'workspace_screen.dart';

/// Read-only, in-memory pager shared by the school directory and class rosters.
/// Its parent keys it by the entire scope and removes it when the session ends.
class _PagedStudents extends StatefulWidget {
  const _PagedStudents({
    required this.title,
    required this.subtitle,
    required this.empty,
    required this.signOut,
    required this.load,
    required this.unavailableTitle,
    this.openPlacement,
    super.key,
  });

  final String title;
  final String subtitle;
  final String empty;
  final String unavailableTitle;
  final ValueChanged<StudentPlacementLink>? openPlacement;
  final VoidCallback signOut;
  final Future<StudentPage> Function(String? after, CancelToken cancel) load;

  @override
  State<_PagedStudents> createState() => _PagedStudentsState();
}

class _PagedStudentsState extends State<_PagedStudents> {
  final _students = <StudentSummary>[];
  final _ids = <String>{};
  final _numbers = <String>{};
  String? _cursor;
  CancelToken? _request;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _request?.cancel();
    _clear();
    super.dispose();
  }

  void _clear() {
    _students.clear();
    _ids.clear();
    _numbers.clear();
    _cursor = null;
  }

  Future<void> _load() async {
    if (_request != null) return;
    final request = CancelToken();
    setState(() {
      _request = request;
      _error = null;
    });
    try {
      final page = await widget.load(_cursor, request);
      if (!mounted || request.isCancelled) return;
      if (page.students.any(
        (student) =>
            _ids.contains(student.id) || _numbers.contains(student.number),
      )) {
        throw const DirectoryFailure(DirectoryFailureKind.invalidResponse);
      }
      setState(() {
        _students.addAll(page.students);
        _ids.addAll(page.students.map((student) => student.id));
        _numbers.addAll(page.students.map((student) => student.number));
        _cursor = page.next;
        _request = null;
      });
    } catch (error) {
      if (!mounted || request.isCancelled) return;
      setState(() {
        if (error is DirectoryFailure &&
            (error.kind == DirectoryFailureKind.signInRequired ||
                error.kind == DirectoryFailureKind.forbidden)) {
          _clear();
        }
        _error = error;
        _request = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_students.isEmpty) {
      if (_request != null) return const _Busy();
      if (_error != null) {
        return Semantics(
          liveRegion: true,
          child: _ErrorNotice(
            _error,
            retry: _load,
            signOut: widget.signOut,
            unavailableTitle: widget.unavailableTitle,
          ),
        );
      }
    }
    return _List(
      count: _students.length + 2,
      item: (_, i) {
        if (i == 0) return _Heading(widget.title, widget.subtitle);
        if (i <= _students.length) {
          final student = _students[i - 1];
          final place = student.placement;
          final open = widget.openPlacement;
          final hasHistory = place != null && open != null;
          return Card(
            child: ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(student.displayName),
              subtitle: Text(
                'Student number: ${student.number}'
                '${hasHistory ? '\nView placement history' : ''}',
              ),
              onTap: hasHistory ? () => open(place) : null,
              trailing: hasHistory ? const Icon(Icons.chevron_right) : null,
            ),
          );
        }
        if (_students.isEmpty) {
          return Semantics(liveRegion: true, child: Text(widget.empty));
        }
        if (_request != null) return const _Busy();
        if (_cursor == null && _error == null) return const SizedBox.shrink();
        return Center(
          child: Column(
            children: [
              if (_error != null)
                Semantics(
                  liveRegion: true,
                  child: const Text('More students could not be loaded.'),
                ),
              OutlinedButton(
                onPressed: _load,
                child: Text(
                  _error == null ? 'Load more students' : 'Retry next page',
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
