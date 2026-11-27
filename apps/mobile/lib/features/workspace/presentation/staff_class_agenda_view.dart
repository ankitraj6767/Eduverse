part of 'workspace_screen.dart';

class _StaffClassAgendaView extends StatefulWidget {
  const _StaffClassAgendaView({
    super.key,
    required this.access,
    required this.school,
    required this.runtime,
  });

  final StaffClassAgendaAccess access;
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffClassAgendaView> createState() => _StaffClassAgendaViewState();
}

class _StaffClassAgendaViewState extends State<_StaffClassAgendaView> {
  final _from = TextEditingController();
  final _to = TextEditingController();
  StaffClassAgendaRange? _range;
  bool _invalid = false;

  bool _back() {
    if (_range == null) return false;
    _clearResult();
    return true;
  }

  void _clearResult() => setState(() {
    _range = null;
    _invalid = false;
  });

  void _review() {
    final range = StaffClassAgendaRange.review(
      widget.access,
      _from.text,
      _to.text,
    );
    if (range != null) FocusScope.of(context).unfocus();
    setState(() {
      _range = range;
      _invalid = range == null;
    });
  }

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    _range = null;
    super.dispose();
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    required bool last,
  }) => TextField(
    controller: controller,
    maxLength: 10,
    decoration: InputDecoration(labelText: label, hintText: 'YYYY-MM-DD'),
    keyboardType: TextInputType.datetime,
    textInputAction: last ? TextInputAction.done : TextInputAction.next,
    onSubmitted: last ? (_) => _review() : null,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: null,
  );

  @override
  Widget build(BuildContext context) {
    final access = widget.access;
    final range = _range;
    final scope =
        '${access.classLabel} · Section: ${access.section} · ${access.yearLabel}';
    if (range == null) {
      return _List(
        count: 6,
        item: (_, i) => switch (i) {
          0 => _Heading('Class agenda', scope),
          1 => Text(
            'Choose 1 to 31 school dates, within '
            '${_labelDateRange(context, access.startsOn, access.endsOn)}.',
          ),
          2 => _field(_from, 'From school date', last: false),
          3 => _field(_to, 'To school date', last: true),
          4 =>
            _invalid
                ? Semantics(
                    liveRegion: true,
                    child: const Text(
                      'Enter a valid YYYY-MM-DD range of up to 31 days within this academic year.',
                    ),
                  )
                : const SizedBox.shrink(),
          _ => FilledButton(
            onPressed: _review,
            child: const Text('View exact class agenda'),
          ),
        },
      );
    }
    return _WorkspacePager<StaffClassAgenda, Never>(
      load: (_, cancel) => widget.runtime.directory.staffClassAgenda(
        widget.school,
        range,
        cancel: cancel,
      ),
      signOut: widget.runtime.session.signOut,
      errorTitle: 'The exact class agenda could not be verified',
      content: (result, page, refresh, _) {
        final calendar = result.calendar;
        final exams = result.exams;
        final local = MaterialLocalizations.of(context);
        final rows = <Widget Function()>[
          () => _Heading(
            'Published class agenda',
            '$scope\n${_labelDateRange(context, range.from, range.to)} (school dates)',
          ),
          () => Text('School time zone: ${result.timezone}'),
          () => Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton(
                onPressed: refresh,
                child: const Text('Refresh exact class agenda'),
              ),
              OutlinedButton(
                onPressed: _clearResult,
                child: const Text('Change school date range'),
              ),
            ],
          ),
          () => _sourceHeading('Published calendar'),
          if (calendar == null)
            () => const Text('Calendar unavailable for this class.')
          else if (calendar.items.isEmpty)
            () =>
                const Text('No published calendar entries in this date range.')
          else ...[
            for (final item in calendar.items)
              () => Card(
                child: ListTile(
                  title: Text(item.title),
                  subtitle: Text(
                    '${item.closure ? 'Closure' : 'Event'} · '
                    '${_labelDateRange(context, item.start, item.end)}',
                  ),
                ),
              ),
            if (calendar.truncated)
              () => const Text(
                'First 50 calendar entries shown. Narrow the date range.',
              ),
          ],
          () => _sourceHeading('Published exams'),
          if (exams == null)
            () => const Text('Exams unavailable for this class.')
          else if (exams.items.isEmpty)
            () => const Text('No published exams in this date range.')
          else ...[
            for (final item in exams.items)
              () => Card(
                child: ListTile(
                  title: Text(item.title),
                  subtitle: Text(
                    '${local.formatMediumDate(item.day)} · '
                    '${item.startsAt} to ${item.endsAt} (school wall time)',
                  ),
                ),
              ),
            if (exams.truncated)
              () => const Text('First 50 exams shown. Narrow the date range.'),
          ],
        ];
        return _List(count: rows.length, item: (_, i) => rows[i]());
      },
    );
  }

  Widget _sourceHeading(String name) => Semantics(
    header: true,
    child: Text(name, style: Theme.of(context).textTheme.titleLarge),
  );
}
