import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/workspace_session.dart';
import '../data/school_directory.dart';
import '../data/workspace_providers.dart';

part 'academic_browse.dart';

enum _WorkspaceArea { students, academics }

class WorkspaceScreen extends ConsumerWidget {
  const WorkspaceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final runtime = ref.watch(workspaceProvider);
    if (runtime == null) {
      return const _Frame(
        child: _Notice(
          'Private workspace unavailable',
          'Private sign-in is not enabled in this build. You can still use the public school lookup.',
        ),
      );
    }
    final session = runtime.session;
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final child = switch (session.phase) {
          SessionPhase.loading => const _Busy(),
          SessionPhase.signedOut => _Notice(
            'Sign in to your workspace',
            session.browserLogoutUnconfirmed
                ? 'You are signed out of the app. Browser sign-out was not confirmed. On a shared device, sign out in the browser too.'
                : session.signInFailed
                ? 'Sign-in could not be completed. Try again.'
                : 'Use the account your school assigned. Sign-in opens in your device browser.',
            actions: [('Sign in', session.signIn)],
          ),
          SessionPhase.restoreFailed => _Notice(
            'Could not restore session',
            'Retry, or remove the saved session and sign in again.',
            actions: [
              ('Retry', session.restore),
              ('Remove saved session', session.signOut),
            ],
          ),
          SessionPhase.eraseFailed => _Notice(
            'Could not remove saved session',
            'The workspace remains locked. Retry removal before handing over this device.',
            actions: [('Retry removal', session.signOut)],
          ),
          SessionPhase.signedIn => _SchoolPicker(
            key: ValueKey(session.generation),
            runtime: runtime,
          ),
        };
        return session.phase == SessionPhase.signedIn
            ? child
            : _Frame(child: child);
      },
    );
  }
}

class _SchoolPicker extends StatefulWidget {
  const _SchoolPicker({required this.runtime, super.key});
  final WorkspaceRuntime runtime;

  @override
  State<_SchoolPicker> createState() => _SchoolPickerState();
}

class _SchoolPickerState extends State<_SchoolPicker> {
  SchoolMembership? _school;
  _WorkspaceArea? _area;
  AcademicYear? _year;
  CancelToken? _request;
  late Future<List<SchoolMembership>> _memberships;

  void _load() {
    _request?.cancel();
    final request = _request = CancelToken();
    _memberships = widget.runtime.directory.memberships(cancel: request);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final school = _school;
    final session = widget.runtime.session;
    return _Frame(
      onSignOut: session.signOut,
      onBack: school == null
          ? null
          : () => setState(() {
              if (_year != null) {
                _year = null;
              } else if (_area != null) {
                _area = null;
              } else {
                _school = null;
                _load();
              }
            }),
      child: school == null
          ? FutureBuilder(
              future: _memberships,
              builder: (_, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const _Busy();
                }
                if (snapshot.hasError) {
                  return _ErrorNotice(
                    snapshot.error,
                    retry: () => setState(_load),
                    signOut: session.signOut,
                  );
                }
                final schools = snapshot.data ?? [];
                if (schools.isEmpty) {
                  return const _Notice(
                    'No schools assigned',
                    'Ask your school administrator to confirm your account and membership.',
                  );
                }
                return _List(
                  count: schools.length + 1,
                  item: (_, i) {
                    if (i == 0) {
                      return const _Heading(
                        'Your schools',
                        'Choose a school your account can access.',
                      );
                    }
                    final candidate = schools[i - 1];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.apartment_outlined),
                        title: Text(candidate.displayName),
                        subtitle: Text(
                          candidate.canReadStudents ||
                                  candidate.canReadAcademics
                              ? 'Open available school tools'
                              : 'No school tools assigned',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => setState(() => _school = candidate),
                      ),
                    );
                  },
                );
              },
            )
          : switch (_area) {
              _WorkspaceArea.students => _StudentList(
                key: ValueKey(('students', school.id)),
                school: school,
                runtime: widget.runtime,
              ),
              _WorkspaceArea.academics => _academicPage(school),
              null => _SchoolTools(
                school: school,
                students: () => setState(() => _area = _WorkspaceArea.students),
                academics: () =>
                    setState(() => _area = _WorkspaceArea.academics),
              ),
            },
    );
  }

  Widget _academicPage(SchoolMembership school) {
    final year = _year;
    final runtime = widget.runtime;
    if (year != null) {
      return _AcademicBrowse<AcademicClass>(
        key: ValueKey(('classes', school.id, year.id)),
        title: year.label,
        subtitle: 'Classes and sections',
        empty: 'No classes or sections are listed for this academic year.',
        load: (cancel) =>
            runtime.directory.academicClasses(school, year, cancel: cancel),
        signOut: runtime.session.signOut,
        row: (_, course) => Card(
          child: ListTile(
            leading: const Icon(Icons.class_outlined),
            title: Text(course.label),
            subtitle: Text('Section: ${course.section}'),
          ),
        ),
      );
    }
    return _AcademicBrowse<AcademicYear>(
      key: ValueKey(('years', school.id)),
      title: 'Academic years',
      subtitle: school.displayName,
      empty: 'No academic years are listed for this school.',
      load: (cancel) => runtime.directory.academicYears(school, cancel: cancel),
      signOut: runtime.session.signOut,
      row: (context, candidate) {
        final dates = MaterialLocalizations.of(context);
        return Card(
          child: ListTile(
            leading: const Icon(Icons.calendar_today_outlined),
            title: Text(candidate.label),
            subtitle: Text(
              'From ${dates.formatMediumDate(candidate.startsOn)} to ${dates.formatMediumDate(candidate.endsOn)}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() => _year = candidate),
          ),
        );
      },
    );
  }
}

class _StudentList extends StatefulWidget {
  const _StudentList({required this.school, required this.runtime, super.key});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StudentList> createState() => _StudentListState();
}

class _StudentListState extends State<_StudentList> {
  final _students = <StudentSummary>[];
  final _ids = <String>{};
  final _numbers = <String>{};
  String? _cursor;
  CancelToken? _request;
  Object? _error;

  @override
  void initState() {
    super.initState();
    if (widget.school.canReadStudents) _load();
  }

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_request != null) return;
    final request = CancelToken();
    setState(() {
      _request = request;
      _error = null;
    });
    try {
      final page = await widget.runtime.directory.students(
        widget.school,
        after: _cursor,
        cancel: request,
      );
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
          _students.clear();
          _ids.clear();
          _numbers.clear();
          _cursor = null;
        }
        _error = error;
        _request = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.school.canReadStudents) {
      return const _Notice(
        'Student directory restricted',
        'Ask your school administrator if you need directory access.',
      );
    }
    if (_students.isEmpty) {
      if (_request != null) return const _Busy();
      if (_error != null) {
        return _ErrorNotice(
          _error,
          retry: _load,
          signOut: widget.runtime.session.signOut,
        );
      }
    }
    return _List(
      count: _students.length + 2,
      item: (_, i) {
        if (i == 0) {
          return _Heading(
            widget.school.displayName,
            'Student directory · Read only',
          );
        }
        if (i <= _students.length) {
          final student = _students[i - 1];
          return Card(
            child: ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(student.displayName),
              subtitle: Text('Student number: ${student.number}'),
            ),
          );
        }
        if (_students.isEmpty) return const Text('No students are listed.');
        if (_request != null) return const _Busy();
        if (_cursor == null && _error == null) return const SizedBox.shrink();
        return Center(
          child: OutlinedButton(
            onPressed: _load,
            child: Text(
              _error == null ? 'Load more students' : 'Retry next page',
            ),
          ),
        );
      },
    );
  }
}

class _Frame extends StatelessWidget {
  const _Frame({required this.child, this.onSignOut, this.onBack});
  final Widget child;
  final VoidCallback? onSignOut;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('School workspace'),
      leading: IconButton(
        tooltip: 'Back',
        icon: const Icon(Icons.arrow_back_rounded),
        onPressed: onBack ?? () => context.go('/'),
      ),
      actions: [
        if (onSignOut != null)
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout_rounded),
            onPressed: onSignOut,
          ),
      ],
    ),
    body: SafeArea(child: child),
  );
}

class _List extends StatelessWidget {
  const _List({required this.count, required this.item});
  final int count;
  final IndexedWidgetBuilder item;
  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 680),
      child: ListView.builder(
        padding: const EdgeInsets.all(20),
        itemCount: count,
        itemBuilder: item,
      ),
    ),
  );
}

class _Busy extends StatelessWidget {
  const _Busy();
  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(
      padding: EdgeInsets.all(16),
      child: CircularProgressIndicator(semanticsLabel: 'Working'),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, this.message);
  final String title;
  final String message;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
        ),
        const SizedBox(height: 6),
        Text(message, style: Theme.of(context).textTheme.bodyLarge),
      ],
    ),
  );
}

class _Notice extends StatelessWidget {
  const _Notice(this.title, this.message, {this.actions = const []});
  final String title;
  final String message;
  final List<(String, VoidCallback)> actions;
  @override
  Widget build(BuildContext context) => _List(
    count: 1,
    item: (_, _) => Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Heading(title, message),
            if (actions.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (label, handler) in actions)
                    FilledButton.tonal(onPressed: handler, child: Text(label)),
                ],
              ),
          ],
        ),
      ),
    ),
  );
}

class _ErrorNotice extends StatelessWidget {
  const _ErrorNotice(this.error, {required this.retry, required this.signOut});
  final Object? error;
  final VoidCallback retry;
  final VoidCallback signOut;
  @override
  Widget build(BuildContext context) => switch (error) {
    DirectoryFailure(:final kind)
        when kind == DirectoryFailureKind.signInRequired =>
      _Notice(
        'Sign in again',
        'Your session is no longer accepted.',
        actions: [('Sign out', signOut)],
      ),
    DirectoryFailure(:final kind) when kind == DirectoryFailureKind.forbidden =>
      const _Notice(
        'Access no longer available',
        'Ask your school administrator to confirm your access.',
      ),
    _ => _Notice(
      'Directory unavailable',
      'School information could not be loaded.',
      actions: [('Try again', retry)],
    ),
  };
}
