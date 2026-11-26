part of 'workspace_screen.dart';

class _SchoolTools extends StatelessWidget {
  const _SchoolTools({
    required this.school,
    required this.students,
    required this.academics,
    required this.assigned,
    required this.children,
    required this.admissions,
  });
  final SchoolMembership school;
  final VoidCallback students;
  final VoidCallback academics;
  final VoidCallback assigned;
  final VoidCallback children;
  final VoidCallback admissions;

  @override
  Widget build(BuildContext context) => _List(
    count: school.canReadAdmissions ? 6 : 5,
    item: (_, i) => switch (i) {
      0 => _Heading(school.displayName, 'School tools · Read only'),
      1 => _tool(
        icon: Icons.people_outline,
        label: 'Student directory',
        description: 'Browse active student records.',
        allowed: school.canReadStudents,
        open: students,
      ),
      2 => _tool(
        icon: Icons.calendar_month_outlined,
        label: 'Academic years and classes',
        description: 'Browse academic years, classes and sections.',
        allowed: school.canReadAcademics,
        open: academics,
      ),
      3 => _tool(
        icon: Icons.badge_outlined,
        label: 'My classes',
        description: 'Open classes assigned to your account.',
        allowed: true,
        open: assigned,
      ),
      4 => _tool(
        icon: Icons.family_restroom_outlined,
        label: 'My children',
        description: 'See children linked to your account at this school.',
        allowed: true,
        open: children,
      ),
      _ => _tool(
        icon: Icons.assignment_outlined,
        label: 'Admissions cases',
        description: 'View applicant cases and stage history.',
        allowed: true,
        open: admissions,
      ),
    },
  );

  Widget _tool({
    required IconData icon,
    required String label,
    required String description,
    required bool allowed,
    required VoidCallback open,
  }) => Card(
    child: ListTile(
      enabled: allowed,
      leading: Icon(allowed ? icon : Icons.lock_outline),
      title: Text(label),
      subtitle: Text(
        allowed ? description : 'Access not assigned to your account.',
      ),
      trailing: allowed ? const Icon(Icons.chevron_right) : null,
      onTap: allowed ? open : null,
    ),
  );
}

class _AcademicBrowse<T> extends StatefulWidget {
  const _AcademicBrowse({
    required this.title,
    required this.subtitle,
    required this.empty,
    required this.load,
    required this.signOut,
    required this.row,
    super.key,
  });

  final String title;
  final String subtitle;
  final String empty;
  final Future<List<T>> Function(CancelToken) load;
  final VoidCallback signOut;
  final Widget Function(BuildContext, T) row;

  @override
  State<_AcademicBrowse<T>> createState() => _AcademicBrowseState<T>();
}

class _AcademicBrowseState<T> extends State<_AcademicBrowse<T>> {
  CancelToken? _request;
  late Future<List<T>> _records;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _request?.cancel();
    final token = _request = CancelToken();
    _records = widget.load(token);
  }

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _records,
    builder: (_, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const _Busy();
      }
      if (snapshot.hasError) {
        return _ErrorNotice(
          snapshot.error,
          retry: () => setState(_reload),
          signOut: widget.signOut,
        );
      }
      final records = snapshot.data ?? [];
      return _List(
        count: records.isEmpty ? 2 : records.length + 1,
        item: (context, i) {
          if (i == 0) return _Heading(widget.title, widget.subtitle);
          if (records.isEmpty) return Text(widget.empty);
          return widget.row(context, records[i - 1]);
        },
      );
    },
  );
}
