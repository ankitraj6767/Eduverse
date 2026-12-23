part of 'workspace_screen.dart';

class _StaffHelpdeskCategoriesView extends StatefulWidget {
  const _StaffHelpdeskCategoriesView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffHelpdeskCategoriesView> createState()=>_StaffHelpdeskCategoriesViewState();
}

class _StaffHelpdeskCategoriesViewState extends State<_StaffHelpdeskCategoriesView> {
  bool _reviewing=false;
  SchoolMembership get school=>widget.school;
  WorkspaceRuntime get runtime=>widget.runtime;
  bool get _canReview=>mounted&&school.permissions.contains('helpdesk.categories.manage')&&
    runtime.session.phase==SessionPhase.signedIn&&!runtime.session.protectedReadsSuspended;
  @override
  void didUpdateWidget(covariant _StaffHelpdeskCategoriesView oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!identical(oldWidget.school,school)||!identical(oldWidget.runtime,runtime)||!_canReview){
      _reviewing=false;
    }
  }
  @override
  Widget build(
    BuildContext context,
  ) {
    final currentSchool=school,currentRuntime=runtime;
    if(_reviewing&&_canReview){
      return _ReviewedHelpdeskCategoryView(
        key:ValueKey(('reviewed-category',currentSchool,currentRuntime,runtime.session.generation,runtime.session.protectedReadEpoch)),
        school:currentSchool,runtime:currentRuntime,close:(){
          if(mounted&&_reviewing&&identical(school,currentSchool)&&identical(runtime,currentRuntime)){
            setState(()=>_reviewing=false);
          }
        },
      );
    }
    return _WorkspacePager<StaffHelpdeskCategoryPage, StaffHelpdeskCategoryCursor>(
    load: (after, cancel) => runtime.directory.staffHelpdeskCategories(
      school,
      after: after,
      cancel: cancel,
    ),
    signOut: runtime.session.signOut,
    errorTitle: 'Helpdesk categories could not be loaded',
    content: (data, page, first, next) => _List(
      count: data.rows.length + 3,
      item: (_, index) {
        if (index == 0) {
          return Column(crossAxisAlignment:CrossAxisAlignment.start,spacing:8,children:[
            _Heading(
              'Helpdesk categories',
              '${school.displayName} · Current configuration · Read only',
            ),
            if(_canReview)
              OutlinedButton(onPressed:(){
                if(_canReview&&identical(school,currentSchool)&&identical(runtime,currentRuntime)){
                  setState(()=>_reviewing=true);
                }
              },child:const Text('Review category settings')),
          ]);
        }
        if (index == 1) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh categories',
          );
        }
        if (index == data.rows.length + 2) {
          return _WorkspacePageEnd(
            page: page,
            empty: data.rows.isEmpty
                ? (page == 1
                      ? 'No helpdesk categories have been configured.'
                      : 'No more helpdesk categories were found.')
                : null,
            onNext: data.next == null ? null : () => next(data.next!),
          );
        }
        final row = data.rows[index - 2];
        return Card(
          child: ListTile(
            title: Text(row.label),
            subtitle: Text(
              'Code: ${row.code}\nStatus: ${row.enabled ? 'Enabled' : 'Disabled'}',
            ),
          ),
        );
      },
    ),
    );
  }
}
