import 'dart:async' show unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/edu_theme.dart';
import '../data/public_admission_forms.dart';
import '../data/school_providers.dart';
import '../domain/school_brand.dart';

class PublicAdmissionFormsScreen extends ConsumerStatefulWidget {
  const PublicAdmissionFormsScreen({
    required this.rawSlug,
    this.rawFormKey,
    this.rawAfter,
    super.key,
  });

  final String rawSlug;
  final String? rawFormKey;
  final String? rawAfter;

  @override
  ConsumerState<PublicAdmissionFormsScreen> createState() =>
      _PublicAdmissionFormsScreenState();
}

class _PublicAdmissionFormsScreenState
    extends ConsumerState<PublicAdmissionFormsScreen> {
  late final AppLifecycleListener _lifecycle;
  ModalRoute<dynamic>? _route;
  bool _refreshing = false;
  int _refreshTicket = 0;

  String get rawSlug => widget.rawSlug;
  String? get rawFormKey => widget.rawFormKey;
  String? get rawAfter => widget.rawAfter;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(_refreshPublishedRoute()),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void didUpdateWidget(PublicAdmissionFormsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rawSlug != rawSlug ||
        oldWidget.rawFormKey != rawFormKey ||
        oldWidget.rawAfter != rawAfter) {
      _refreshTicket++;
      _refreshing = false;
    }
  }

  Future<void> _refreshPublishedRoute() async {
    if (!mounted || _route?.isCurrent != true) return;
    final slug = SchoolSlug.tryParse(rawSlug);
    final key = rawFormKey == null ? null : PublicFormKey.tryParse(rawFormKey!);
    final after = rawAfter == null ? null : PublicFormKey.tryParse(rawAfter!);
    if (slug == null ||
        (rawFormKey != null && key == null) ||
        (rawAfter != null && after == null)) {
      return;
    }
    final ticket = ++_refreshTicket;
    setState(() => _refreshing = true);
    var published = false;
    try {
      // Hide the previous preview first and reprove the public school before
      // issuing a new exact form or catalogue request.
      final brand = await ref.refresh(schoolBrandProvider(slug).future);
      published = brand.slug == slug;
    } on Object {
      // The profile provider retains its normal error and retry presentation.
    }
    if (!mounted || ticket != _refreshTicket) return;
    if (published) {
      if (key == null) {
        ref.invalidate(
          publishedAdmissionFormsProvider((slug: slug, after: after)),
        );
      } else {
        ref.invalidate(publicAdmissionFormProvider((slug: slug, key: key)));
      }
    }
    setState(() => _refreshing = false);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slug = SchoolSlug.tryParse(rawSlug);
    final rawKey = rawFormKey;
    final key = rawKey == null ? null : PublicFormKey.tryParse(rawKey);
    final after = rawAfter == null ? null : PublicFormKey.tryParse(rawAfter!);
    final fallback = slug == null
        ? '/'
        : key == null
        ? '/schools/${slug.value}'
        : _catalogue(slug, after);
    final backLabel = slug == null
        ? 'Back to school search'
        : key == null
        ? 'Back to school profile'
        : 'Back to admission forms';
    if (slug == null ||
        (rawKey != null && key == null) ||
        (rawAfter != null && after == null)) {
      return _FormsFrame(
        fallback: fallback,
        backLabel: backLabel,
        child: const _Status(
          title: 'Invalid admission form address',
          message: 'Open admissions from the school’s public profile.',
        ),
      );
    }
    final statusLink = key != null && slug.value == rawSlug
        ? OutlinedButton(
            onPressed: () => context.goNamed(
              'applicant-status',
              pathParameters: {'slug': slug.value, 'formKey': key.value},
            ),
            child: const Text('Check my application status'),
          )
        : null;
    final profile = ref.watch(schoolBrandProvider(slug));
    if (_refreshing) {
      return _FormsFrame(
        fallback: fallback,
        backLabel: backLabel,
        statusLink: statusLink,
        child: const _Loading('Checking the public school profile'),
      );
    }
    return profile.when(
          skipLoadingOnRefresh: false,
          loading: () => _FormsFrame(
            statusLink: statusLink,
            fallback: fallback,
            backLabel: backLabel,
            child: const _Loading('Checking the public school profile'),
          ),
          error: (error, _) => _FormsFrame(
            statusLink: statusLink,
            fallback: fallback,
            backLabel: backLabel,
            child: _failure(
              error,
              notFoundTitle: 'School not available',
              notFoundMessage: 'This school is not currently publicly listed.',
              retry: () => ref.invalidate(schoolBrandProvider(slug)),
            ),
          ),
          data: (brand) => Theme(
            data: EduTheme.build(
              Theme.of(context).brightness,
              brand: Color(brand.brandColor),
            ),
            child: _FormsFrame(
              statusLink: statusLink,
              fallback: fallback,
              backLabel: backLabel,
              child: key == null
                  ? _FormsList(brand: brand, after: after)
                  : _FormDetail(
                      brand: brand,
                      formKey: key,
                      exactSlug: rawSlug == slug.value,
                    ),
            ),
          ),
        );
  }
}

String _catalogue(SchoolSlug slug, PublicFormKey? after) =>
    '/schools/${slug.value}/admission-forms'
    '${after == null ? '' : '?after=${after.value}'}';

class _FormsList extends ConsumerWidget {
  const _FormsList({required this.brand, required this.after});
  final SchoolBrand brand;
  final PublicFormKey? after;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = publishedAdmissionFormsProvider((
      slug: brand.slug,
      after: after,
    ));
    return _PageColumn(
      children: [
        _Heading('Admission forms', school: brand.displayName),
        const Text(
          'Browse the forms published by your school. Applications are not '
          'submitted from this mobile preview.',
        ),
        ref
            .watch(provider)
            .when(
              skipLoadingOnRefresh: false,
              loading: () =>
                  const _Loading('Loading published admission forms'),
              error: (error, _) => _failure(
                error,
                notFoundTitle: 'Admissions not available',
                notFoundMessage:
                    'Admission forms are not publicly available for this school.',
                retry: () => ref.invalidate(provider),
              ),
              data: (page) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (page.items.isEmpty)
                    _Status(
                      title: after == null
                          ? 'No published forms'
                          : 'No more published forms',
                      message: 'Contact the school for current admissions information.',
                    ),
                  for (final form in page.items)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.description_outlined),
                        title: Text(form.title),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () async {
                          final path = '/schools/${brand.slug.value}/admission-forms/'
                              '${form.key.value}';
                          final current = after;
                          await context.push<void>(
                            current == null ? path : '$path?after=${current.value}',
                          );
                          if (context.mounted) ref.invalidate(provider);
                        },
                      ),
                    ),
                  if (page.nextAfter != null)
                    OutlinedButton(
                      onPressed: () => context.go(_catalogue(brand.slug, page.nextAfter)),
                      child: const Text('Next page of published forms'),
                    ),
                ],
              ),
            ),
        if (after != null)
          OutlinedButton(
            onPressed: () => context.go(_catalogue(brand.slug, null)),
            child: const Text('First page of published forms'),
          ),
      ],
    );
  }
}

class _FormDetail extends ConsumerWidget {
  const _FormDetail({
    required this.brand,
    required this.formKey,
    required this.exactSlug,
  });
  final SchoolBrand brand;
  final PublicFormKey formKey;
  final bool exactSlug;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = publicAdmissionFormProvider((
      slug: brand.slug,
      key: formKey,
    ));
    return ref
        .watch(provider)
        .when(
          skipLoadingOnRefresh: false,
          loading: () => const _Loading('Loading admission form preview'),
          error: (error, _) => _failure(
            error,
            notFoundTitle: 'This form is no longer available',
            notFoundMessage: 'Go back to admission forms for the school.',
            retry: () => ref.invalidate(provider),
          ),
          data: (form) => _PageColumn(
            children: [
              _Heading(form.title, school: brand.displayName),
              const Text(
                'Read-only preview. Nothing is collected or submitted here.',
              ),
              if (exactSlug)
                OutlinedButton(
                  onPressed: () => context.goNamed(
                    'applicant-submission',
                    pathParameters: {
                      'slug': brand.slug.value,
                      'formKey': formKey.value,
                    },
                  ),
                  child: const Text('Open private application'),
                ),
              if (form.guidance.trim().isNotEmpty)
                _PageColumn(
                  children: [
                    _Heading('Application guidance', small: true),
                    Text(form.guidance),
                  ],
                ),
              if (form.questions.isEmpty)
                const Text('There are no additional published questions.')
              else ...[
                _Heading('Form questions', small: true),
                for (final (index, question) in form.questions.indexed)
                  _QuestionCard(index: index + 1, question: question),
              ],
            ],
          ),
        );
  }
}

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({required this.index, required this.question});
  final int index;
  final PublicAdmissionQuestion question;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(EduSpace.m),
      child: _PageColumn(
        children: [
          _Heading('$index. ${question.label}', small: true),
          Text(question.required ? 'Required' : 'Optional'),
          for (final option in question.options) Text('• $option'),
        ],
      ),
    ),
  );
}

class _FormsFrame extends StatelessWidget {
  const _FormsFrame({
    required this.fallback,
    required this.backLabel,
    required this.child,
    this.statusLink,
  });
  final Widget? statusLink;
  final String fallback;
  final String backLabel;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        tooltip: backLabel,
        icon: const BackButtonIcon(),
        onPressed: () =>
            context.canPop() ? context.pop() : context.go(fallback),
      ),
      title: const Text('Admissions'),
    ),
    body: SafeArea(
      top: false,
      child: SingleChildScrollView(
        key: ValueKey(fallback),
        padding: const EdgeInsets.fromLTRB(
          EduSpace.m,
          EduSpace.m,
          EduSpace.m,
          EduSpace.xxl,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: _PageColumn(children: [child, ?statusLink]),
          ),
        ),
      ),
    ),
  );
}

class _PageColumn extends StatelessWidget {
  const _PageColumn({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: EduSpace.s,
    children: children,
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, {this.school, this.small = false});
  final String title;
  final String? school;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _PageColumn(
      children: [
        if (school case final name?)
          Text(name, style: theme.textTheme.labelLarge),
        Semantics(
          header: true,
          child: Text(
            title,
            style: small
                ? theme.textTheme.titleMedium
                : theme.textTheme.headlineMedium,
          ),
        ),
      ],
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: _PageColumn(
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: CircularProgressIndicator(semanticsLabel: label),
        ),
        ExcludeSemantics(child: Text(label)),
      ],
    ),
  );
}

class _Status extends StatelessWidget {
  const _Status({required this.title, required this.message, this.retry});
  final String title;
  final String message;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: _PageColumn(
      children: [
        _Heading(title, small: true),
        Text(message),
        if (retry != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: retry,
              child: const Text('Try again'),
            ),
          ),
      ],
    ),
  );
}

_Status _failure(
  Object error, {
  required String notFoundTitle,
  required String notFoundMessage,
  required VoidCallback retry,
}) => switch (error is SchoolFailure ? error.kind : null) {
  SchoolFailureKind.notFound => _Status(
    title: notFoundTitle,
    message: notFoundMessage,
  ),
  SchoolFailureKind.configuration => const _Status(
    title: 'Admissions preview is not configured',
    message: 'Ask your Eduverse administrator to check the app’s API settings.',
  ),
  SchoolFailureKind.invalidResponse => _Status(
    title: 'Admission form details unavailable',
    message: 'The school directory did not return valid details.',
    retry: retry,
  ),
  _ => _Status(
    title: 'Could not reach admissions',
    message: 'Check your connection and try again.',
    retry: retry,
  ),
};
