part of 'workspace_screen.dart';

/// Built only in the selected school's protected dashboard. While the row is
/// absent or unproved it contributes no visual affordance or semantics.
class _MemberLibraryDashboardTile extends StatefulWidget {
  const _MemberLibraryDashboardTile({
    required this.school,
    required this.gateway,
    required this.open,
    super.key,
  });

  final SchoolMembership school;
  final LibraryNavigationCapabilityGateway gateway;
  final VoidCallback open;

  @override
  State<_MemberLibraryDashboardTile> createState() =>
      _MemberLibraryDashboardTileState();
}

class _MemberLibraryDashboardTileState
    extends State<_MemberLibraryDashboardTile> {
  CancelToken? _request;
  late Future<LibraryNavigationAvailability?> _availability;

  void _check() {
    _request?.cancel();
    final request = _request = CancelToken();
    _availability = widget.gateway.check(widget.school, cancel: request);
  }

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void didUpdateWidget(_MemberLibraryDashboardTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.gateway, widget.gateway)) {
      _check();
    }
  }

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _availability,
    builder: (_, snapshot) {
      final proof = snapshot.data;
      if (snapshot.connectionState != ConnectionState.done ||
          !widget.gateway.canShow(widget.school, proof)) {
        return const SizedBox.shrink();
      }
      return Card(
        child: ListTile(
          leading: const Icon(Icons.local_library_outlined),
          title: const Text('Library catalog'),
          subtitle: const Text(
            'Browse titles and active copy counts shared by the school.',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () {
            if (widget.gateway.canShow(widget.school, proof)) widget.open();
          },
        ),
      );
    },
  );
}
